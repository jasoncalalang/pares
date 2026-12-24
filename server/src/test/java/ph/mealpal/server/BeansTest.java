package ph.mealpal.server;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.anthropic.client.AnthropicClient;
import io.smallrye.config.PropertiesConfigSource;
import io.smallrye.config.SmallRyeConfigBuilder;
import jakarta.enterprise.inject.Instance;
import java.lang.reflect.Proxy;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import ph.mealpal.server.accounts.AccessTokens;
import ph.mealpal.server.accounts.AccountsConfig;
import ph.mealpal.server.accounts.AccountsUnavailable;
import ph.mealpal.server.accounts.SignIns;
import ph.mealpal.server.db.DatabaseConfig;
import ph.mealpal.server.prices.JdbcPriceBook;
import ph.mealpal.server.prices.NoPriceBook;
import ph.mealpal.server.prices.PriceBook;
import ph.mealpal.server.prices.PriceRuns;
import ph.mealpal.server.prices.PricesConfig;

/** The price book's wiring, which the Quarkus tests replace with fakes. */
class BeansTest {

    private final Beans beans = new Beans();

    /** Stands in for the client bean; asking for the client is as far as a test may go. */
    @SuppressWarnings("unchecked")
    private final Instance<AnthropicClient> client = (Instance<AnthropicClient>) Proxy.newProxyInstance(
            getClass().getClassLoader(), new Class<?>[] {Instance.class}, (proxy, method, args) -> {
                throw new UnsupportedOperationException("asked Anthropic");
            });

    private static PricesConfig config(String... settings) {
        Map<String, String> all = new HashMap<>(Map.of("mealpal.prices.stores", "palengke",
                "mealpal.prices.source-hosts", "da.gov.ph"));
        for (int i = 0; i < settings.length; i += 2) {
            all.put("mealpal.prices." + settings[i], settings[i + 1]);
        }
        return new SmallRyeConfigBuilder().withMapping(PricesConfig.class)
                .withSources(new PropertiesConfigSource(all, "test", 100)).build().getConfigMapping(PricesConfig.class);
    }

    private static DatabaseConfig database(String url) {
        return () -> Optional.of(url);
    }

    @Test
    void withADatabaseTheBookIsThere() {
        assertInstanceOf(JdbcPriceBook.class, beans.priceBook(
                database("jdbc:postgresql://127.0.0.1:5432/postgres?user=postgres")));
        assertThrows(IllegalStateException.class, () -> beans.priceBook(database("postgres")));
    }

    @Test
    void accountsNeedTheSignInServiceAndTheDatabase() {
        DatabaseConfig database = database("jdbc:postgresql://127.0.0.1:5432/postgres?user=postgres");
        AccountsConfig issuer = () -> Optional.of("http://127.0.0.1:54321/auth/v1");
        assertInstanceOf(AccessTokens.class, beans.signIns(issuer, database));
        // Turned on by half: told at startup, not to the first person who signs in.
        IllegalStateException e = assertThrows(IllegalStateException.class,
                () -> beans.signIns(issuer, Optional::empty));
        assertTrue(e.getMessage().contains("mealpal.database.url"), e.getMessage());
        assertThrows(IllegalStateException.class, () -> beans.signIns(() -> Optional.of("mealpal"), database));
        // Off: the rest of the server works as before.
        for (DatabaseConfig either : List.<DatabaseConfig>of(database, Optional::empty)) {
            SignIns off = beans.signIns(Optional::empty, either);
            assertThrows(AccountsUnavailable.class, () -> off.user("a.b.c"));
        }
    }

    @Test
    void withoutOneThereAreNoPricesAndARunIsNotQuietlyLost() {
        PriceBook book = assertInstanceOf(NoPriceBook.class, beans.priceBook(Optional::empty));
        assertTrue(book.currentUnitPrices().isEmpty());
        assertThrows(IllegalStateException.class,
                () -> book.record("sesn_1", LocalDate.of(2026, 11, 22), List.of()));
    }

    @Test
    void aRunIsReadFromTheMemoryStoreThatWasSet() {
        PriceRuns runs = beans.priceRuns(client, config("memory-store-id", "memstore_1"));
        assertEquals("asked Anthropic",
                assertThrows(UnsupportedOperationException.class, () -> runs.find("sesn_1")).getMessage());
        PriceRuns unset = beans.priceRuns(client, config());
        assertThrows(IllegalStateException.class, () -> unset.find("sesn_1"));
    }

    @Test
    void aFolderOfReportsTakesTheMemoryStoresPlace(@TempDir Path folder) throws Exception {
        Files.writeString(folder.resolve("try-1.json"), "{}");
        PriceRuns runs = beans.priceRuns(client,
                config("memory-store-id", "memstore_1", "reports-dir", folder.toString()));
        assertEquals("{}", runs.find("try-1").orElseThrow().report());
    }
}
