package ph.mealpal.server.accounts;

import io.smallrye.config.ConfigMapping;
import java.util.Optional;

/** Accounts, off until the issuer is set. They also need the database ({@code mealpal.database.url}). */
@ConfigMapping(prefix = "mealpal.accounts")
public interface AccountsConfig {

    /**
     * What Supabase Auth writes in a token's {@code iss}: {@code https://<project>.supabase.co/auth/v1}, and
     * for the local one always {@code http://127.0.0.1:54321/auth/v1}, whatever address the app reaches it at.
     */
    Optional<String> issuer();
}
