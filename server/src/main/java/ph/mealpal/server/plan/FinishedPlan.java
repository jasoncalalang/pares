package ph.mealpal.server.plan;

/** What a plan was asked for and the week it came to. */
public record FinishedPlan(PlanRequest request, WeekPlan week) {}
