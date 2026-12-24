package ph.mealpal.server.accounts;

/** The access token does not prove who is calling: expired, altered, or never ours. Signing in again fixes it. */
public class InvalidToken extends RuntimeException {

    public InvalidToken(String message) {
        super(message);
    }
}
