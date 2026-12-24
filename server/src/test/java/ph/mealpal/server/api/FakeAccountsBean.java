package ph.mealpal.server.api;

import io.quarkus.test.Mock;
import jakarta.inject.Singleton;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import ph.mealpal.server.accounts.Accounts;
import ph.mealpal.server.accounts.InvalidToken;
import ph.mealpal.server.accounts.SavedWeek;
import ph.mealpal.server.accounts.SavedWeekSummary;
import ph.mealpal.server.plan.PlanRequest;
import ph.mealpal.server.plan.WeekPlan;

/** Saved weeks in memory for @QuarkusTest; JdbcAccountsTest covers the real store. */
@Mock
@Singleton
public class FakeAccountsBean implements Accounts {

    private final Map<UUID, Map<String, SavedWeek>> weeks = new LinkedHashMap<>();
    final Set<UUID> deleted = new HashSet<>();

    void reset() {
        weeks.clear();
        deleted.clear();
    }

    private Map<String, SavedWeek> of(UUID user) {
        return weeks.computeIfAbsent(user, u -> new LinkedHashMap<>());
    }

    @Override
    public List<SavedWeekSummary> weeks(UUID user) {
        return new ArrayList<>(of(user).values()).reversed().stream()
                .map(w -> new SavedWeekSummary(w.planId(), w.savedAt(), w.request())).toList();
    }

    @Override
    public Optional<SavedWeek> week(UUID user, String planId) {
        return Optional.ofNullable(of(user).get(planId));
    }

    @Override
    public SavedWeek save(UUID user, String planId, PlanRequest request, WeekPlan week) {
        if (deleted.contains(user)) {
            throw new InvalidToken("This account has been deleted.");
        }
        SavedWeek saved = new SavedWeek(planId, Instant.parse("2026-12-24T08:00:00.123456Z"), request, week);
        of(user).put(planId, saved);
        return saved;
    }

    @Override
    public void remove(UUID user, String planId) {
        of(user).remove(planId);
    }

    @Override
    public void delete(UUID user) {
        weeks.remove(user);
        deleted.add(user);
    }
}
