package ph.mealpal.server.prices;

import java.time.LocalDate;

/**
 * One run of the price checker: its session, the Manila date it wrote its prices, and prices.json as
 * written. The date is the memory store's, not the one the agent put in the file.
 */
public record PriceRun(String sessionId, LocalDate runOn, String report) {}
