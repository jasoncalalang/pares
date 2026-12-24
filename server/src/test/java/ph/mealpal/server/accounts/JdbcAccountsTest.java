package ph.mealpal.server.accounts;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import ph.mealpal.server.bank.Ingredient;
import ph.mealpal.server.bank.Slot;
import ph.mealpal.server.db.Database;
import ph.mealpal.server.db.TestDatabase;
import ph.mealpal.server.plan.Goal;
import ph.mealpal.server.plan.PlanRequest;
import ph.mealpal.server.plan.PlannedDay;
import ph.mealpal.server.plan.PlannedIngredient;
import ph.mealpal.server.plan.PlannedMeal;
import ph.mealpal.server.plan.WeekPlan;
import ph.mealpal.server.plan.Weekday;

@Tag("postgres")
class JdbcAccountsTest {

    private static final PlanRequest REQUEST =
            new PlanRequest(2087, 2500, Goal.LOSE, List.of("palengke", "puregold"));

    private static TestDatabase db;
    private static JdbcAccounts accounts;

    private UUID ana;
    private UUID ben;

    @BeforeAll
    static void migrate() throws Exception {
        db = TestDatabase.create();
        accounts = new JdbcAccounts(Database.dataSource(db.url()));
    }

    @AfterAll
    static void drop() throws SQLException {
        db.close();
    }

    /** Every test has two people nobody else has. */
    @BeforeEach
    void twoPeople() throws SQLException {
        ana = UUID.randomUUID();
        ben = UUID.randomUUID();
        run("insert into auth.users (id) values ('" + ana + "'), ('" + ben + "')");
    }

    private static void run(String sql) throws SQLException {
        try (Connection c = db.dataSource().getConnection(); Statement s = c.createStatement()) {
            s.execute(sql);
        }
    }

    private static long count(String sql) throws SQLException {
        try (Connection c = db.dataSource().getConnection(); Statement s = c.createStatement();
                ResultSet r = s.executeQuery(sql)) {
            r.next();
            return r.getLong(1);
        }
    }

    private static WeekPlan week(String dish, int pricePhp) {
        return new WeekPlan(List.of(new PlannedDay(Weekday.MON, List.of(new PlannedMeal(Slot.LUNCH, "tinola", dish,
                640, pricePhp, "tinola", 1.25, List.of(new PlannedIngredient("chicken", "Chicken (bone in)",
                        Ingredient.Kind.POULTRY, Ingredient.Unit.G, 187.5, 41.25)))))));
    }

    private static List<String> plans(UUID user) {
        return accounts.weeks(user).stream().map(SavedWeekSummary::planId).toList();
    }

    @Test
    void aWeekComesBackAsItWasSaved() {
        WeekPlan week = week("Tinola with malunggay", 95);
        SavedWeek saved = accounts.save(ana, "sesn_1", REQUEST, week);
        assertEquals("sesn_1", saved.planId());
        assertEquals(REQUEST, saved.request());
        assertEquals(week, saved.week());
        assertTrue(Duration.between(saved.savedAt(), Instant.now()).abs().toMinutes() < 5, saved.savedAt() + "");
        assertEquals(Optional.of(saved), accounts.week(ana, "sesn_1"));
        assertEquals(List.of(new SavedWeekSummary("sesn_1", saved.savedAt(), REQUEST)), accounts.weeks(ana));
    }

    @Test
    void savingAPlanAgainReplacesItsMealsAndKeepsItsDate() throws SQLException {
        accounts.save(ana, "sesn_1", REQUEST, week("Tinola", 95));
        run("update accounts.saved_weeks set saved_at = '2026-12-01T10:00:00Z' where user_id = '" + ana + "'");
        SavedWeek again = accounts.save(ana, "sesn_1", REQUEST, week("Chicken adobo", 88));
        assertEquals(Instant.parse("2026-12-01T10:00:00Z"), again.savedAt());
        assertEquals(week("Chicken adobo", 88), again.week());
        assertEquals(Optional.of(again), accounts.week(ana, "sesn_1"));
        assertEquals(1, accounts.weeks(ana).size());
    }

    @Test
    void theLastSavedWeekComesFirst() {
        accounts.save(ana, "first", REQUEST, week("Tinola", 95));
        accounts.save(ana, "second", REQUEST, week("Tinola", 95));
        accounts.save(ana, "first", REQUEST, week("Chicken adobo", 88));
        assertEquals(List.of("second", "first"), plans(ana));
    }

    @Test
    void nobodySeesOrTouchesAnotherPersonsWeeks() {
        accounts.save(ana, "sesn_1", REQUEST, week("Tinola", 95));
        assertEquals(List.of(), accounts.weeks(ben));
        assertEquals(Optional.empty(), accounts.week(ben, "sesn_1"));
        accounts.remove(ben, "sesn_1");
        accounts.save(ben, "sesn_1", REQUEST, week("Chicken adobo", 88));
        assertEquals(week("Tinola", 95), accounts.week(ana, "sesn_1").orElseThrow().week());
    }

    @Test
    void aRemovedWeekIsGoneAndRemovingItAgainIsFine() {
        accounts.save(ana, "sesn_1", REQUEST, week("Tinola", 95));
        accounts.remove(ana, "sesn_1");
        accounts.remove(ana, "sesn_1");
        assertEquals(List.of(), plans(ana));
    }

    @Test
    void deletingAnAccountTakesTheSignInItsLogAndItsWeeksAndNobodyElses() throws SQLException {
        for (UUID user : List.of(ana, ben)) {
            accounts.save(user, "sesn_1", REQUEST, week("Tinola", 95));
            run("insert into auth.audit_log_entries (id, payload) values (gen_random_uuid(), "
                    + "'{\"action\": \"login\", \"actor_id\": \"" + user
                    + "\", \"actor_username\": \"someone@example.com\"}')");
        }
        accounts.delete(ana);
        assertEquals(0, count("select count(*) from auth.users where id = '" + ana + "'"));
        assertEquals(0, count("select count(*) from accounts.saved_weeks where user_id = '" + ana + "'"));
        // Supabase's own log names the person by email, and no foreign key takes it along.
        assertEquals(0, count(log(ana)));
        assertEquals(1, count(log(ben)));
        assertEquals(1, plans(ben).size());
        accounts.delete(ana);
    }

    private static String log(UUID user) {
        return "select count(*) from auth.audit_log_entries where payload ->> 'actor_id' = '" + user + "'";
    }

    @Test
    void aSignInThatOutlivesItsAccountCannotSave() {
        accounts.delete(ana);
        assertThrows(InvalidToken.class, () -> accounts.save(ana, "sesn_1", REQUEST, week("Tinola", 95)));
    }

    @Test
    void theTableSitsOutsideTheApiSchemaWithRowSecurityOn() throws SQLException {
        assertEquals(1, count("""
                select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
                where n.nspname = 'accounts' and c.relname = 'saved_weeks' and c.relrowsecurity"""));
    }

    @Test
    void aDatabaseThatDoesNotAnswerIsNotThePersonsFault() {
        JdbcAccounts nowhere = new JdbcAccounts(
                Database.dataSource("jdbc:postgresql://127.0.0.1:1/postgres?user=postgres"));
        AccountsUnavailable e = assertThrows(AccountsUnavailable.class, () -> nowhere.weeks(ana));
        assertTrue(e.getMessage().startsWith("Could not read the saved weeks"), e.getMessage());
    }
}
