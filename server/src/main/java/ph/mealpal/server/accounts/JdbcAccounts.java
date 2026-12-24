package ph.mealpal.server.accounts;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import javax.sql.DataSource;
import ph.mealpal.server.plan.PlanRequest;
import ph.mealpal.server.plan.WeekPlan;

/** Saved weeks in Postgres (supabase/migrations), beside the auth schema Supabase Auth keeps its users in. */
public final class JdbcAccounts implements Accounts {

    /** The total a week carries is worked out from its days, so it is written and not read back. */
    private static final ObjectMapper JSON = new ObjectMapper()
            .configure(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES, false);

    private static final String FOREIGN_KEY_VIOLATION = "23503";

    private final DataSource dataSource;

    public JdbcAccounts(DataSource dataSource) {
        this.dataSource = dataSource;
    }

    @Override
    public List<SavedWeekSummary> weeks(UUID user) {
        return run("read the saved weeks", """
                select plan_id, saved_at, request from accounts.saved_weeks
                where user_id = ? order by saved_at desc""", s -> {
            s.setObject(1, user);
            List<SavedWeekSummary> weeks = new ArrayList<>();
            try (ResultSet r = s.executeQuery()) {
                while (r.next()) {
                    weeks.add(new SavedWeekSummary(r.getString(1), instant(r, 2),
                            read(r.getString(3), PlanRequest.class)));
                }
            }
            return weeks;
        });
    }

    @Override
    public Optional<SavedWeek> week(UUID user, String planId) {
        return run("read the saved week", """
                select saved_at, request, week from accounts.saved_weeks where user_id = ? and plan_id = ?""", s -> {
            s.setObject(1, user);
            s.setString(2, planId);
            try (ResultSet r = s.executeQuery()) {
                return r.next()
                        ? Optional.of(new SavedWeek(planId, instant(r, 1), read(r.getString(2), PlanRequest.class),
                                read(r.getString(3), WeekPlan.class)))
                        : Optional.empty();
            }
        });
    }

    @Override
    public SavedWeek save(UUID user, String planId, PlanRequest request, WeekPlan week) {
        return run("save the week", """
                insert into accounts.saved_weeks (user_id, plan_id, request, week) values (?, ?, ?::jsonb, ?::jsonb)
                on conflict (user_id, plan_id) do update set request = excluded.request, week = excluded.week
                returning saved_at""", s -> {
            s.setObject(1, user);
            s.setString(2, planId);
            s.setString(3, write(request));
            s.setString(4, write(week));
            try (ResultSet r = s.executeQuery()) {
                r.next();
                return new SavedWeek(planId, instant(r, 1), request, week);
            } catch (SQLException e) {
                if (FOREIGN_KEY_VIOLATION.equals(e.getSQLState())) {
                    throw new InvalidToken("This account has been deleted.");
                }
                throw e;
            }
        });
    }

    @Override
    public void remove(UUID user, String planId) {
        run("remove the saved week", "delete from accounts.saved_weeks where user_id = ? and plan_id = ?", s -> {
            s.setObject(1, user);
            s.setString(2, planId);
            return s.executeUpdate();
        });
    }

    /** Supabase Auth logs each sign-in with the person's email, and no foreign key takes those rows along. */
    @Override
    public void delete(UUID user) {
        run("delete the account", """
                with log as (delete from auth.audit_log_entries where payload ->> 'actor_id' = ?)
                delete from auth.users where id = ?""", s -> {
            s.setString(1, user.toString());
            s.setObject(2, user);
            return s.executeUpdate();
        });
    }

    private static Instant instant(ResultSet r, int column) throws SQLException {
        return r.getObject(column, OffsetDateTime.class).toInstant();
    }

    private interface Work<T> {
        T with(PreparedStatement s) throws SQLException;
    }

    private <T> T run(String what, String sql, Work<T> work) {
        try (Connection c = dataSource.getConnection(); PreparedStatement s = c.prepareStatement(sql)) {
            return work.with(s);
        } catch (SQLException e) {
            throw new AccountsUnavailable("Could not " + what + ": " + e.getMessage(), e);
        }
    }

    private static String write(Object value) {
        try {
            return JSON.writeValueAsString(value);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException(e);
        }
    }

    private static <T> T read(String json, Class<T> type) {
        try {
            return JSON.readValue(json, type);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("A saved week is not readable: " + e.getOriginalMessage(), e);
        }
    }
}
