package ph.mealpal.server.prices;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.logging.Handler;
import java.util.logging.LogRecord;
import java.util.logging.Logger;
import org.junit.jupiter.api.Test;
import org.postgresql.ds.PGSimpleDataSource;

class PriceDatabaseTest {

    @Test
    void theUrlCarriesEverythingAndASlowDatabaseIsGivenUpOn() {
        PGSimpleDataSource db = PriceDatabase.dataSource("jdbc:postgresql://aws-0-ap-southeast-1.pooler.supabase.com"
                + ":5432/postgres?user=postgres.abc&password=made-up&sslmode=require");
        assertEquals("aws-0-ap-southeast-1.pooler.supabase.com", db.getServerNames()[0]);
        assertEquals("postgres", db.getDatabaseName());
        assertEquals("postgres.abc", db.getUser());
        assertEquals("made-up", db.getPassword());
        assertEquals("require", db.getSslMode());
        assertTrue(db.getConnectTimeout() > 0 && db.getConnectTimeout() <= 5, "a plan waits on this");
        assertTrue(db.getSocketTimeout() > 0 && db.getSocketTimeout() <= 10, "and on this");
    }

    @Test
    void anAtSignInThePasswordIsNoUserInfo() {
        assertEquals("made@up", PriceDatabase.dataSource(
                "jdbc:postgresql://127.0.0.1/postgres?user=postgres&password=made@up").getPassword());
    }

    @Test
    void aUrlThatIsNoJdbcUrlIsRefusedWithoutRepeatingThePassword() {
        // The first is what Supabase's Connect dialog shows before its JDBC tab is picked.
        List<String> driverSaid = new ArrayList<>();
        Handler listener = new Handler() {
            @Override
            public void publish(LogRecord record) {
                driverSaid.add(record.getMessage() + Arrays.toString(record.getParameters()));
            }

            @Override
            public void flush() {}

            @Override
            public void close() {}
        };
        Logger driver = Logger.getLogger("org.postgresql");
        driver.addHandler(listener);
        for (String url : List.of("postgresql://postgres.abc:made-up@host:5432/postgres",
                "jdbc:postgresql://host:port/postgres?password=made-up", "",
                // The same with jdbc: put in front. The driver takes user:password@host for the host's name,
                // and repeats it in its own log or in every failed connection.
                "jdbc:postgresql://postgres.abc:made-up@host:5432/postgres?sslmode=require",
                "jdbc:postgresql://postgres.abc:made-up@host/postgres")) {
            IllegalStateException e = assertThrows(IllegalStateException.class, () -> PriceDatabase.dataSource(url));
            assertTrue(e.getMessage().contains("mealpal.prices.database-url"), e.getMessage());
            for (Throwable t = e; t != null; t = t.getCause()) {
                assertFalse(String.valueOf(t.getMessage()).contains("made-up"), t.toString());
            }
        }
        driver.removeHandler(listener);
        assertFalse(driverSaid.toString().contains("made-up"), driverSaid.toString());
    }
}
