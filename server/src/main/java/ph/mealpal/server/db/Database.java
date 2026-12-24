package ph.mealpal.server.db;

import java.util.regex.Pattern;
import org.postgresql.ds.PGSimpleDataSource;

/**
 * Connects to the server's Postgres: the price book and the saved weeks. There is no pool: a connection
 * is opened when a plan starts or someone opens their weeks, and the server scales to zero in between.
 */
public final class Database {

    /**
     * The driver has no user:password@host form: it takes all of that for the host's name and writes it,
     * password included, to its own log. So the shape is checked before the driver sees the URL.
     */
    private static final Pattern SHAPE = Pattern.compile("jdbc:postgresql://[\\w.-]+(:\\d+)?/[^@?]*(\\?.*)?");

    private Database() {}

    /** Reads the JDBC URL without connecting. The URL holds the password, so no error repeats it. */
    public static PGSimpleDataSource dataSource(String url) {
        if (!SHAPE.matcher(url).matches()) {
            throw notAUrl();
        }
        PGSimpleDataSource db = new PGSimpleDataSource();
        try {
            db.setURL(url);
        } catch (RuntimeException e) {
            throw notAUrl();
        }
        db.setApplicationName("mealpal-api");
        db.setConnectTimeout(5);
        db.setSocketTimeout(10);
        return db;
    }

    private static IllegalStateException notAUrl() {
        return new IllegalStateException("mealpal.database.url is not a Postgres JDBC URL; it looks like "
                + "jdbc:postgresql://<host>:5432/postgres?user=<user>&password=<password>&sslmode=require");
    }
}
