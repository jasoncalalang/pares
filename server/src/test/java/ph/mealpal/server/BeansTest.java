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
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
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

    @Test
    void withADatabaseTheBookIsThere() {
        assertInstanceOf(JdbcPriceBook.class, beans.priceBook(
                config("database-url", "jdbc:postgresql://127.0.0.1:5432/postgres?user=postgres")));
        assertThrows(IllegalStateException.class, () -> beans.priceBook(config("database-url", "postgres")));
    }

    @Test
    void withoutOneThereAreNoPricesAndARunIsNotQuietlyLost() {
        PriceBook book = assertInstanceOf(NoPriceBook.class, beans.priceBook(config()));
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
