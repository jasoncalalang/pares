package ph.mealpal.server.accounts;

import java.util.List;
import java.util.Optional;
import java.util.UUID;
import ph.mealpal.server.plan.PlanRequest;
import ph.mealpal.server.plan.WeekPlan;

/**
 * What the server keeps for people who sign in: their saved weeks. Every call names whose; a
 * {@link AccountsUnavailable} means the database did not answer.
 */
public interface Accounts {

    /** The person's weeks, the last saved first. */
    List<SavedWeekSummary> weeks(UUID user);

    Optional<SavedWeek> week(UUID user, String planId);

    /**
     * Keeps the plan's week, in place of an earlier one from the same plan, whose date stays. Throws
     * {@link InvalidToken} when the account is gone: a sign-in outlives its account by up to an hour.
     */
    SavedWeek save(UUID user, String planId, PlanRequest request, WeekPlan week);

    /** Removes the week if there is one. */
    void remove(UUID user, String planId);

    /** Deletes the person: their sign-in, its log, and every week they kept. */
    void delete(UUID user);
}
