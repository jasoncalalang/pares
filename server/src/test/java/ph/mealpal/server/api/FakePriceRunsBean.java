package ph.mealpal.server.api;

import io.quarkus.test.Mock;
import jakarta.inject.Singleton;
import java.util.HashMap;
import java.util.Map;
import java.util.Optional;
import ph.mealpal.server.prices.PriceRun;
import ph.mealpal.server.prices.PriceRuns;

/** The price book memory store in @QuarkusTest: what each session wrote to it. */
@Mock
@Singleton
public class FakePriceRunsBean implements PriceRuns {

    public final Map<String, PriceRun> written = new HashMap<>();

    @Override
    public Optional<PriceRun> find(String sessionId) {
        return Optional.ofNullable(written.get(sessionId));
    }
}
