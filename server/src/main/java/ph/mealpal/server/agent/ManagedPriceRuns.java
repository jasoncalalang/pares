package ph.mealpal.server.agent;

import com.anthropic.client.AnthropicClient;
import com.anthropic.models.beta.memorystores.memories.BetaManagedAgentsMemoryView;
import com.anthropic.models.beta.memorystores.memoryversions.BetaManagedAgentsMemoryVersion;
import com.anthropic.models.beta.memorystores.memoryversions.MemoryVersionListParams;
import com.anthropic.models.beta.sessions.events.BetaManagedAgentsSessionEventType;
import com.anthropic.models.beta.sessions.events.EventListParams;
import java.time.ZoneId;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;
import java.util.function.Supplier;
import org.jboss.logging.Logger;
import ph.mealpal.server.prices.PriceRun;
import ph.mealpal.server.prices.PriceRuns;

/**
 * Finds what a session wrote to the price book's memory store. The store keeps every version of a file
 * with the session that wrote it, so a run that stopped before its prices is not credited with last
 * week's, and any other agent's session, which cannot write there, has no version at all.
 */
public final class ManagedPriceRuns implements PriceRuns {

    private static final Logger LOG = Logger.getLogger(ManagedPriceRuns.class);

    private static final String PRICES = "/prices.json";
    private static final ZoneId MANILA = ZoneId.of("Asia/Manila");

    private final Supplier<AnthropicClient> client;
    private final Optional<String> memoryStoreId;

    public ManagedPriceRuns(Supplier<AnthropicClient> client, Optional<String> memoryStoreId) {
        this.client = client;
        this.memoryStoreId = memoryStoreId;
    }

    @Override
    public Optional<PriceRun> find(String sessionId) {
        String store = memoryStoreId.orElseThrow(() -> new IllegalStateException(
                "mealpal.prices.memory-store-id is not set; copy it from anthropic/claude-lock.json"));
        var versions = client.get().beta().memoryStores().memoryVersions().list(store, MemoryVersionListParams.builder()
                .sessionId(sessionId)
                .view(BetaManagedAgentsMemoryView.FULL)
                .build());
        return versions.autoPager().stream()
                .filter(v -> v.path().filter(PRICES::equals).isPresent())
                .max(Comparator.comparing(BetaManagedAgentsMemoryVersion::createdAt))
                // A deleted file's version has no content.
                .flatMap(last -> last.content().map(prices -> new PriceRun(sessionId,
                        last.createdAt().atZoneSameInstant(MANILA).toLocalDate(), prices)))
                .filter(run -> !waitingForAPerson(sessionId));
    }

    /**
     * Whether the session stopped only until a person allows a tool call. A run is recorded once, so
     * taking it now would keep half a report; it stops again when it is done.
     */
    private boolean waitingForAPerson(String sessionId) {
        boolean waiting = client.get().beta().sessions().events().list(sessionId, EventListParams.builder()
                        .types(List.of(BetaManagedAgentsSessionEventType.SESSION_STATUS_IDLE,
                                BetaManagedAgentsSessionEventType.SESSION_STATUS_TERMINATED))
                        .order(EventListParams.Order.DESC)
                        .limit(1)
                        .build())
                .data().stream().findFirst()
                .filter(e -> e.isSessionStatusIdle() && e.asSessionStatusIdle().stopReason().isRequiresAction())
                .isPresent();
        if (waiting) {
            LOG.warnf("Price run %s waits for a person to allow or deny a tool call in the Console; "
                    + "its prices are not recorded until then", sessionId);
        }
        return waiting;
    }
}
