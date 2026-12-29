package vc;

/** A request that is turned down, with words that may be shown to anybody. */
final class Refusal extends RuntimeException {
    final int code;
    /** One word for the program, or null. */
    final String why;

    Refusal(int code, String why, String message) {
        super(message, null, false, false);
        this.code = code;
        this.why = why;
    }
}
