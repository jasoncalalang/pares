package ph.mealpal.server.prices;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import org.junit.jupiter.api.Test;
import ph.mealpal.server.bank.MealBank;
import ph.mealpal.server.prices.Observation.Status;
import ph.mealpal.server.prices.PriceCollector.Result;

class PriceCollectorTest {

    private static final LocalDate RUN_ON = LocalDate.of(2026, 11, 22);
    private static final PriceKey RICE = new PriceKey("rice", "palengke");

    private final Map<String, PriceRun> written = new HashMap<>();
    private final FakePriceBook book = new FakePriceBook();
    private final PriceCollector collector = new PriceCollector(id -> Optional.ofNullable(written.get(id)),
            new PriceIntake(MealBank.fromClasspath("meal-bank.json"), Set.of("palengke"), Set.of("da.gov.ph")), book);

    private void wrote(String sessionId, String... pricesPerKilo) {
        List<String> lines = List.of(pricesPerKilo).stream().map("""
                {"ingredientId": "rice", "store": "palengke", "pricePhp": %s, "per": {"qty": 1, "unit": "kg"},
                 "source": "DA", "sourceUrl": "https://www.da.gov.ph/a.pdf", "observedOn": "2026-11-21"}"""::formatted)
                .toList();
        written.put(sessionId, new PriceRun(sessionId, RUN_ON, "{\"prices\": [" + String.join(",", lines) + "]}"));
    }

    @Test
    void aFinishedRunIsCheckedAndRecorded() {
        wrote("sesn_1", "52");
        assertEquals(Result.RECORDED, collector.collect("sesn_1"));
        assertEquals(RUN_ON, book.runs.get("sesn_1").runOn());
        assertEquals(Map.of(RICE, new BigDecimal("0.052000")), book.prices);
    }

    @Test
    void aLaterRunIsHeldAgainstTheLastAcceptedPrice() {
        wrote("sesn_1", "52");
        collector.collect("sesn_1");
        wrote("sesn_2", "90");
        assertEquals(Result.RECORDED, collector.collect("sesn_2"));
        assertEquals(Status.HELD, book.runs.get("sesn_2").observations().getFirst().status());
        assertEquals(new BigDecimal("0.052000"), book.prices.get(RICE));
    }

    @Test
    void theSameRunIsRecordedOnce() {
        wrote("sesn_1", "52");
        collector.collect("sesn_1");
        assertEquals(Result.ALREADY_RECORDED, collector.collect("sesn_1"));
    }

    @Test
    void anotherAgentsSessionLeavesTheBookAlone() {
        assertEquals(Result.NOT_A_PRICE_RUN, collector.collect("sesn_planner"));
        assertEquals(Map.of(), book.runs);
    }

    @Test
    void aFileThatIsNoReportRecordsNothingAndIsNotAskedForAgain() {
        written.put("sesn_1", new PriceRun("sesn_1", RUN_ON, "I could not find any prices."));
        assertEquals(Result.UNREADABLE, collector.collect("sesn_1"));
        assertEquals(Map.of(), book.runs);
    }

    @Test
    void aBookThatCannotBeWrittenIsAFailureSoTheEventIsSentAgain() {
        wrote("sesn_1", "52");
        book.failure = new IllegalStateException("database is down");
        assertThrows(IllegalStateException.class, () -> collector.collect("sesn_1"));

        book.failure = null;
        book.recordFailure = new IllegalStateException("database went away");
        assertThrows(IllegalStateException.class, () -> collector.collect("sesn_1"));

        book.recordFailure = null;
        assertEquals(Result.RECORDED, collector.collect("sesn_1"));
    }
}
