package ph.mealpal.server.accounts;

/** Accounts are off, or the sign-in service or the database does not answer. Not the caller's doing. */
public class AccountsUnavailable extends RuntimeException {

    public AccountsUnavailable(String message, Throwable cause) {
        super(message, cause);
    }
}
