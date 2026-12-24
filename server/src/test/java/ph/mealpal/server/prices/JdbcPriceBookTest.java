package ph.mealpal.server.prices;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.math.BigDecimal;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import ph.mealpal.server.bank.MealBank;
import ph.mealpal.server.db.Database;
import ph.mealpal.server.db.TestDatabase;
import ph.mealpal.server.prices.Observation.Status;

@Tag("postgres")
class JdbcPriceBookTest {

    private static TestDatabase db;
    private static JdbcPriceBook book;

    @BeforeAll
    static void migrate() throws Exception {
        db = TestDatabase.create();
        book = new JdbcPriceBook(Database.dataSource(db.url()));
    }

    @AfterAll
    static void drop() throws SQLException {
        db.close();
    }

    private static Observation seen(String ingredient, String store, String unitPrice, String observedOn,
            Status status) {
        return new Observation(ingredient, store, new BigDecimal("52"), BigDecimal.ONE, "kg",
                status == Status.REJECTED ? null : new BigDecimal(unitPrice), "DA Bantay Presyo",
                "https://www.da.gov.ph/prices.pdf", observedOn == null ? null : LocalDate.parse(observedOn), status,
                status == Status.ACCEPTED ? null : "why", "{\"ingredientId\": \"" + ingredient + "\"}");
    }

    private static long count(String sql) throws SQLException {
        try (Connection c = db.dataSource().getConnection(); Statement s = c.createStatement();
                ResultSet r = s.executeQuery(sql)) {
            r.next();
            return r.getLong(1);
        }
    }

    /** The tests share a database, so each starts from an empty book whatever ran before it. */
    @BeforeEach
    void emptyTheBook() throws SQLException {
        try (Connection c = db.dataSource().getConnection(); Statement s = c.createStatement()) {
            s.execute("truncate pricebook.runs cascade");
        }
    }

    @Test
    void theTablesSitOutsideTheApiSchemaWithRowSecurityOn() throws SQLException {
        assertEquals(2, count("""
                select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
                where n.nspname = 'pricebook' and c.relname in ('runs', 'observations') and c.relrowsecurity"""));
        assertEquals(0, count("""
                select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
                where n.nspname = 'public' and c.relkind in ('r', 'v')"""));
    }

    @Test
    void onlyTheLatestAcceptedPriceIsCurrent() {
        assertTrue(book.record("sesn_week1", LocalDate.of(2026, 11, 15), List.of(
                seen("rice", "palengke", "0.050000", "2026-11-14", Status.ACCEPTED),
                seen("egg", "palengke", "8.000000", "2026-11-14", Status.ACCEPTED))));
        assertTrue(book.record("sesn_week2", LocalDate.of(2026, 11, 22), List.of(
                seen("rice", "palengke", "0.052000", "2026-11-21", Status.ACCEPTED),
                seen("egg", "palengke", "16.000000", "2026-11-21", Status.HELD),
                seen("garlic", "palengke", null, "2026-11-21", Status.REJECTED),
                seen("rice", "puregold", "0.060000", "2026-11-20", Status.ACCEPTED))));

        assertEquals(Map.of(
                new PriceKey("rice", "palengke"), new BigDecimal("0.052000"),
                new PriceKey("rice", "puregold"), new BigDecimal("0.060000"),
                new PriceKey("egg", "palengke"), new BigDecimal("8.000000")), book.currentUnitPrices());
    }

    @Test
    void aRunIsRecordedOncePerSession() throws SQLException {
        List<Observation> run = List.of(seen("vinegar", "puregold", "0.050000", "2026-11-21", Status.ACCEPTED));
        assertTrue(book.record("sesn_twice", LocalDate.of(2026, 11, 22), run));
        assertFalse(book.record("sesn_twice", LocalDate.of(2026, 11, 22), run));
        assertEquals(1, count("select count(*) from pricebook.observations where ingredient_id = 'vinegar'"));
    }

    @Test
    void heldAndRejectedLinesAreKeptWithTheirReasonAndTheAgentsWords() throws SQLException {
        book.record("sesn_review", LocalDate.of(2026, 11, 22), List.of(
                seen("calamansi", "palengke", null, null, Status.REJECTED)));
        assertEquals(1, count("""
                select count(*) from pricebook.observations
                where ingredient_id = 'calamansi' and status = 'rejected' and reason = 'why'
                  and raw ->> 'ingredientId' = 'calamansi'"""));
    }

    @Test
    void theSchemaRefusesAnAcceptedPriceWithoutAUnitPrice() throws SQLException {
        try (Connection c = db.dataSource().getConnection(); Statement s = c.createStatement()) {
            s.execute("insert into pricebook.runs (session_id, run_on) values ('sesn_bad', '2026-11-22')");
            assertThrows(SQLException.class, () -> s.execute("""
                    insert into pricebook.observations (run_id, ingredient_id, store_id, status, raw)
                    select id, 'rice', 'palengke', 'accepted', '{}' from pricebook.runs
                    where session_id = 'sesn_bad'"""));
        }
    }

    @Test
    void whateverTheAgentWritesTheRunIsRecorded() throws SQLException {
        String good = """
                {"ingredientId": "tomato", "store": "palengke", "pricePhp": 80, "per": {"qty": 1, "unit": "kg"},
                 "source": "DA", "sourceUrl": "https://www.da.gov.ph/a.pdf", "observedOn": "2026-11-21"}""";
        String report = "{\"prices\": [" + String.join(",", good,
                good.replace("tomato", "tom\\u0000ato"),
                good.replace("tomato", "carrot").replace("\"DA\"", "\"\\u0000 \\ud800\""),
                good.replace("tomato", "potato").replace("80", "1e999"),
                good.replace("tomato", "cabbage").replace("80", "1e300"),
                good.replace("tomato", "corn").replace("\"qty\": 1", "\"qty\": 1e300"),
                good.replace("tomato", "squash").replace("80", "99999999999"),
                "null", "[]", "7") + "]}";
        PriceIntake intake = new PriceIntake(MealBank.fromClasspath("meal-bank.json"), Set.of("palengke"),
                Set.of("da.gov.ph"));
        LocalDate runOn = LocalDate.of(2026, 11, 22);
        assertTrue(book.record("sesn_hostile", runOn, intake.check(PriceReport.parse(report), runOn, Map.of())));
        assertEquals(10, count("""
                select count(*) from pricebook.observations o join pricebook.runs r on r.id = o.run_id
                where r.session_id = 'sesn_hostile'"""));
        assertEquals(new BigDecimal("0.080000"), book.currentUnitPrices().get(new PriceKey("tomato", "palengke")));
    }

    @Test
    void aHeldPriceAPersonAcceptsBecomesCurrent() throws SQLException {
        book.record("sesn_held", LocalDate.of(2026, 11, 22), List.of(
                seen("okra", "palengke", "0.300000", "2026-11-21", Status.HELD)));
        assertEquals(null, book.currentUnitPrices().get(new PriceKey("okra", "palengke")));
        try (Connection c = db.dataSource().getConnection(); Statement s = c.createStatement()) {
            // The statement server/README.md gives for it.
            s.executeUpdate("update pricebook.observations set status = 'accepted' where status = 'held' and id = "
                    + count("select max(id) from pricebook.observations where ingredient_id = 'okra'"));
        }
        assertEquals(new BigDecimal("0.300000"), book.currentUnitPrices().get(new PriceKey("okra", "palengke")));
    }

    @Test
    void aRunThatFailsHalfwayLeavesNothingSoItCanBeSentAgain() throws SQLException {
        LocalDate runOn = LocalDate.of(2026, 11, 22);
        Observation good = seen("carrot", "palengke", "0.120000", "2026-11-21", Status.ACCEPTED);
        // The table refuses an accepted line without a unit price.
        Observation refused = new Observation("radish", "palengke", BigDecimal.TEN, BigDecimal.ONE, "kg", null, "DA",
                "https://www.da.gov.ph/a.pdf", LocalDate.of(2026, 11, 21), Status.ACCEPTED, null, "{}");
        assertThrows(IllegalStateException.class, () -> book.record("sesn_half", runOn, List.of(good, refused)));
        assertEquals(0, count("select count(*) from pricebook.runs where session_id = 'sesn_half'"));
        assertTrue(book.record("sesn_half", runOn, List.of(good)));
    }
}
