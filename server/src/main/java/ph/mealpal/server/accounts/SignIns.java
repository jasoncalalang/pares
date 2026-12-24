package ph.mealpal.server.accounts;

import java.util.UUID;

/** Who a sign-in belongs to. */
public interface SignIns {

    /**
     * The person the access token was issued to. Throws {@link InvalidToken} for one that does not hold,
     * {@link AccountsUnavailable} when that cannot be told.
     */
    UUID user(String token);
}
