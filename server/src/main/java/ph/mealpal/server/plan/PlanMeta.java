package ph.mealpal.server.plan;

import java.math.BigDecimal;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.TreeMap;

/**
 * What a plan was asked for and the store prices it was made with, stored as the session's metadata so
 * any server instance can check a submission without a database. The prices stay with the plan: a plan
 * is worked out again on every read, and next week's prices must not change a week already accepted.
 * "app" marks MealPal's sessions apart from other agents in the same workspace.
 */
public record PlanMeta(PlanRequest request, Map<String, BigDecimal> prices) {

    static final String APP = "mealpal";

    /** Managed Agents takes 16 pairs with values of up to 512 characters; five pairs hold the request. */
    private static final int MAX_VALUE = 512;
    private static final int MAX_PRICE_PAIRS = 11;

    public static Map<String, String> write(PlanRequest r, Map<String, BigDecimal> prices) {
        Map<String, String> m = new LinkedHashMap<>();
        m.put("app", APP);
        m.put("targetKcal", Integer.toString(r.targetKcal()));
        m.put("budgetPhp", Integer.toString(r.budgetPhp()));
        m.put("goal", r.goal().json());
        m.put("storeIds", String.join(",", r.storeIds()));
        writePrices(prices, m);
        return m;
    }

    /** "egg:8,rice:0.052" under prices1, running on into prices2 and so forth. */
    private static void writePrices(Map<String, BigDecimal> prices, Map<String, String> m) {
        int pair = 1;
        StringBuilder value = new StringBuilder();
        for (Map.Entry<String, BigDecimal> e : new TreeMap<>(prices).entrySet()) {
            String price = e.getKey() + ":" + e.getValue().stripTrailingZeros().toPlainString();
            if (!value.isEmpty() && value.length() + 1 + price.length() > MAX_VALUE) {
                m.put("prices" + pair++, value.toString());
                value.setLength(0);
            }
            value.append(value.isEmpty() ? "" : ",").append(price);
        }
        if (!value.isEmpty()) {
            m.put("prices" + pair, value.toString());
        }
        if (pair > MAX_PRICE_PAIRS) {
            throw new IllegalStateException("The prices of " + prices.size() + " ingredients do not fit in a session's metadata");
        }
    }

    /** The plan's request and prices, or empty when the session is not a MealPal plan. */
    public static Optional<PlanMeta> read(Map<String, String> m) {
        if (!APP.equals(m.get("app"))) {
            return Optional.empty();
        }
        try {
            List<String> stores = Arrays.stream(m.getOrDefault("storeIds", "").split(","))
                    .filter(s -> !s.isBlank())
                    .toList();
            PlanRequest request = new PlanRequest(
                    Integer.parseInt(m.get("targetKcal")),
                    Integer.parseInt(m.get("budgetPhp")),
                    Goal.fromJson(m.get("goal")),
                    stores);
            return Optional.of(new PlanMeta(request, readPrices(m)));
        } catch (RuntimeException e) {
            return Optional.empty();
        }
    }

    private static Map<String, BigDecimal> readPrices(Map<String, String> m) {
        Map<String, BigDecimal> prices = new TreeMap<>();
        for (int pair = 1; m.containsKey("prices" + pair); pair++) {
            for (String price : m.get("prices" + pair).split(",")) {
                int colon = price.lastIndexOf(':');
                prices.put(price.substring(0, colon), new BigDecimal(price.substring(colon + 1)));
            }
        }
        return prices;
    }
}
