package ph.mealpal.server.db;

import io.smallrye.config.ConfigMapping;
import java.util.Optional;

/**
 * The server's Postgres. Without one the server plans from the meal bank's estimates and keeps no
 * accounts.
 */
@ConfigMapping(prefix = "mealpal.database")
public interface DatabaseConfig {

    /** The JDBC URL, user and password included; supabase/migrations makes the tables. */
    Optional<String> url();
}
