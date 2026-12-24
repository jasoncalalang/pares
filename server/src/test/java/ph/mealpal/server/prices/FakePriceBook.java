package ph.mealpal.server.prices;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import ph.mealpal.server.prices.Observation.Status;

/** A price book in memory that keeps to the PriceBook contract; JdbcPriceBookTest covers the real one. */
public class FakePriceBook implements PriceBook {

    public record Run(LocalDate runOn, List<Observation> observations) {}

    public final Map<String, Run> runs = new LinkedHashMap<>();
    public final Map<PriceKey, BigDecimal> prices = new HashMap<>();
    public RuntimeException failure;
    /** Fails only the write, as a database that goes away halfway does. */
    public RuntimeException recordFailure;

    public void reset() {
        runs.clear();
        prices.clear();
        failure = null;
        recordFailure = null;
    }

    @Override
    public Map<PriceKey, BigDecimal> currentUnitPrices() {
        if (failure != null) {
            throw failure;
        }
        return Map.copyOf(prices);
    }

    @Override
    public boolean record(String sessionId, LocalDate runOn, List<Observation> observations) {
        if (failure != null) {
            throw failure;
        }
        if (recordFailure != null) {
            throw recordFailure;
        }
        if (runs.putIfAbsent(sessionId, new Run(runOn, observations)) != null) {
            return false;
        }
        observations.stream().filter(o -> o.status() == Status.ACCEPTED)
                .forEach(o -> prices.put(new PriceKey(o.ingredientId(), o.storeId()), o.unitPricePhp()));
        return true;
    }
}
