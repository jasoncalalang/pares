package ph.mealpal.server.prices;

import java.util.Optional;

/** Where the price checker leaves its report. */
public interface PriceRuns {

    /** What a session reported; empty when it wrote no prices, as any session but the price checker's has not. */
    Optional<PriceRun> find(String sessionId);
}
