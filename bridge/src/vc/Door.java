package vc;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * The friends' door: a small web server that expects the worst. Java's own has no limits for one connection, so this one
 * reads HTTP itself, and only the little of it that is needed. Every connection has a time by which it must have got on
 * with its request; {@link #sweep} closes it otherwise, whether it hangs while reading or while writing.
 *
 * All friends may come from the same address (a tunnel, a relay), so nothing is counted by address. Connections without a
 * valid token are strangers: there is room for a few, and a new one pushes out the oldest. Friends are never pushed out.
 */
final class Door {
    static final int STRANGERS = 32;
    /** For one friend at the same time: two that wait for news, and pictures. */
    static final int EACH = 16;
    private static final int HEAD = 8 << 10;

    record Request(String method, String path, Map<String, String> query, String token, byte[] body, Visit visit) {}

    record Answer(int code, String type, byte[] body) {}

    interface Rooms {
        /** Whoever this token belongs to, or null. */
        Object guest(String token);

        /** The most bytes this call may send, for a friend or a stranger. */
        int limit(String path, boolean guest);

        /** Never throws anything but what is meant as an answer. */
        Answer answer(Request request, Object guest);
    }

    /** One connection. */
    final class Visit {
        private final Socket socket;
        private volatile long due;
        Object guest;
        int wrong;

        Visit(Socket socket) {
            this.socket = socket;
        }

        void within(int seconds) {
            due = System.nanoTime() + seconds * 1_000_000_000L;
        }

        void close() {
            try {
                socket.close();
            } catch (IOException e) {
                // It is gone either way.
            }
        }
    }

    private final Rooms rooms;
    private final ServerSocket server;
    private final Set<Visit> all = ConcurrentHashMap.newKeySet();
    private final LinkedHashSet<Visit> strangers = new LinkedHashSet<>();
    private final Map<Object, Integer> guests = new HashMap<>();
    private volatile boolean closed;

    /** Opens the first free port from this one on. */
    Door(int port, boolean lan, Rooms rooms) throws IOException {
        this.rooms = rooms;
        ServerSocket found = null;
        for (int i = 0; found == null; i++) {
            var s = new ServerSocket();
            try {
                s.bind(lan ? new InetSocketAddress(port + i) : new InetSocketAddress(InetAddress.getByName("127.0.0.1"), port + i), 64);
                found = s;
            } catch (IOException e) {
                s.close();
                if (i == 20) throw e;
            }
        }
        server = found;
        thread("vc-door", this::receive).start();
    }

    int port() {
        return server.getLocalPort();
    }

    private static Thread thread(String name, Runnable work) {
        var t = new Thread(null, work, name, 512 << 10);
        t.setDaemon(true);
        return t;
    }

    private void receive() {
        while (!closed) {
            try {
                Visit visit = new Visit(server.accept());
                visit.within(10);
                all.add(visit);
                Visit oldest = null;
                synchronized (strangers) {
                    if (strangers.size() >= STRANGERS) {
                        Iterator<Visit> first = strangers.iterator();
                        oldest = first.next();
                        first.remove();
                    }
                    strangers.add(visit);
                }
                thread("vc-friend", () -> serve(visit)).start();
                if (oldest != null) {
                    oldest.close();
                    Thread.sleep(5); // a crowd: give those who are in a moment
                }
            } catch (IOException e) {
                if (closed) return;
                try {
                    Thread.sleep(50); // too many open files, say
                } catch (InterruptedException x) {
                    return;
                }
            } catch (InterruptedException e) {
                return;
            } catch (OutOfMemoryError e) {
                System.err.println("The friends' door is overrun: " + e.getMessage());
            }
        }
    }

    /** Closes connections that are over their time. Called about once a second. */
    void sweep() {
        long now = System.nanoTime();
        for (Visit v : all) if (now - v.due > 0) v.close();
    }

    void close() {
        closed = true;
        try {
            server.close();
        } catch (IOException e) {
            // Nobody comes in any more either way.
        }
        all.forEach(Visit::close);
    }

    /** A connection belongs to the friend whose token it showed last, or to the strangers. False if this friend has too many. */
    private boolean seat(Visit visit, Object guest) {
        if (guest == visit.guest) return true;
        synchronized (strangers) {
            if (guest != null && guests.getOrDefault(guest, 0) >= EACH) return false;
            leave(visit);
            visit.guest = guest;
            if (guest == null) strangers.add(visit);
            else guests.merge(guest, 1, Integer::sum);
        }
        return true;
    }

    private void leave(Visit visit) {
        synchronized (strangers) {
            strangers.remove(visit);
            if (visit.guest != null) guests.computeIfPresent(visit.guest, (g, n) -> n > 1 ? n - 1 : null);
            visit.guest = null;
        }
    }

    private void serve(Visit visit) {
        try (Socket socket = visit.socket) {
            socket.setTcpNoDelay(true);
            var in = new BufferedInputStream(socket.getInputStream(), 4096);
            boolean more = true;
            while (more && !closed) more = one(visit, in);
        } catch (IOException e) {
            // They left, or were too slow.
        } catch (Throwable e) {
            System.err.println("At the friends' door: " + e.getClass().getSimpleName());
        } finally {
            leave(visit);
            all.remove(visit);
        }
    }

    /** Reads one request and answers it. False if the connection ends with it. */
    private boolean one(Visit visit, InputStream in) throws IOException {
        visit.within(visit.guest == null ? 10 : 60); // between two requests
        int first = in.read();
        if (first < 0) return false;
        visit.within(5);
        String head = head(first, in);
        if (head == null) return refuse(visit, in, 431, "That request is too long");
        String[] lines = head.split("\r?\n");
        String[] start = lines[0].split(" ");
        if (start.length != 3 || !start[2].matches("HTTP/1\\.[01]") || !start[1].startsWith("/")) return refuse(visit, in, 400, "That is not a request");
        if (!start[0].equals("GET") && !start[0].equals("POST")) return refuse(visit, in, 405, "Only GET and POST");
        boolean keep = start[2].endsWith("1");
        int length = 0;
        boolean expects = false, sized = false;
        String token = "";
        for (int i = 1; i < lines.length; i++) {
            int colon = lines[i].indexOf(':');
            if (colon < 1) return refuse(visit, in, 400, "That is not a request");
            String value = lines[i].substring(colon + 1).strip();
            switch (lines[i].substring(0, colon).toLowerCase(Locale.ROOT)) {
                case "content-length" -> {
                    if (sized || !value.matches("\\d{1,9}")) return refuse(visit, in, 400, "That is not a request");
                    sized = true;
                    length = Integer.parseInt(value);
                }
                case "transfer-encoding" -> {
                    return refuse(visit, in, 411, "Say how long the request is");
                }
                // Web pages send it, the game does not.
                case "origin" -> {
                    return refuse(visit, in, 403, "Not for web pages");
                }
                case "connection" -> keep = !value.equalsIgnoreCase("close") && (keep || value.equalsIgnoreCase("keep-alive"));
                case "expect" -> expects = true;
                case "x-seat" -> token = value;
                default -> { }
            }
        }
        Object guest = token.isEmpty() ? null : rooms.guest(token);
        if (!seat(visit, guest)) return refuse(visit, in, 429, "Too many connections at once");
        int question = start[1].indexOf('?');
        String path = question < 0 ? start[1] : start[1].substring(0, question);
        if (length > rooms.limit(path, guest != null)) return refuse(visit, in, 413, "That is too much at once");
        if (expects && length > 0) socketWrite(visit, "HTTP/1.1 100 Continue\r\n\r\n".getBytes(StandardCharsets.US_ASCII));
        visit.within(guest == null ? 5 : 20);
        byte[] body = in.readNBytes(length);
        if (body.length < length) return false;
        var query = new HashMap<String, String>();
        if (question >= 0) for (String part : start[1].substring(question + 1).split("&")) {
            String[] kv = part.split("=", 2);
            if (kv.length == 2) query.put(kv[0], kv[1]);
        }
        visit.within(60); // for the answer to be found, news and pictures may take a while
        Answer answer = rooms.answer(new Request(start[0], path, query, token, body, visit), guest);
        keep &= !closed && visit.wrong < 5;
        visit.within(30);
        send(visit, answer, keep);
        if (!keep) drain(visit, in);
        return keep;
    }

    /** Everything up to the empty line, or null if that is too much. */
    private static String head(int first, InputStream in) throws IOException {
        var out = new ByteArrayOutputStream(512);
        int last = 0;
        for (int b = first; ; b = in.read()) {
            if (b < 0) throw new IOException("ended early");
            out.write(b);
            if (b == '\n') {
                if (last == '\n') return out.toString(StandardCharsets.ISO_8859_1).stripTrailing();
                last = b;
            } else if (b != '\r') last = b;
            if (out.size() > HEAD) return null;
        }
    }

    private static boolean refuse(Visit visit, InputStream in, int code, String error) throws IOException {
        visit.within(5);
        send(visit, json(code, Map.of("ok", false, "error", error)), false);
        drain(visit, in);
        return false;
    }

    /** What is still on its way is read and forgotten, otherwise the answer could get lost with the connection. */
    private static void drain(Visit visit, InputStream in) throws IOException {
        visit.within(2);
        visit.socket.shutdownOutput();
        byte[] waste = new byte[8192];
        for (int total = 0, n; total < 1 << 20 && (n = in.read(waste)) > 0; ) total += n;
    }

    static Answer json(int code, Object body) {
        return new Answer(code, "application/json", Json.GSON.toJson(body).getBytes(StandardCharsets.UTF_8));
    }

    private static void send(Visit visit, Answer answer, boolean keep) throws IOException {
        String head = "HTTP/1.1 " + answer.code + " " + (answer.code == 200 ? "OK" : "No") + "\r\nContent-Type: " + answer.type
                + "\r\nContent-Length: " + answer.body.length + "\r\nConnection: " + (keep ? "keep-alive" : "close") + "\r\n\r\n";
        byte[] first = head.getBytes(StandardCharsets.US_ASCII);
        byte[] all = java.util.Arrays.copyOf(first, first.length + answer.body.length);
        System.arraycopy(answer.body, 0, all, first.length, answer.body.length);
        socketWrite(visit, all);
    }

    private static void socketWrite(Visit visit, byte[] bytes) throws IOException {
        visit.socket.getOutputStream().write(bytes);
    }
}
