package vc;

/** So many at once, and then so many a second. */
final class Allowance {
    private final double most;
    private final double perSecond;
    private double left;
    private long seen = System.nanoTime();

    Allowance(double most, double perSecond) {
        this.most = most;
        this.perSecond = perSecond;
        left = most;
    }

    /** Takes one. False if there is none left now. */
    synchronized boolean take() {
        refill();
        if (left < 1) return false;
        left--;
        return true;
    }

    synchronized boolean empty() {
        refill();
        return left < 1;
    }

    private void refill() {
        long now = System.nanoTime();
        left = Math.min(most, left + (now - seen) / 1e9 * perSecond);
        seen = now;
    }
}
