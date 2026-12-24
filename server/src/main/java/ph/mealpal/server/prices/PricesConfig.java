package ph.mealpal.server.prices;

import io.smallrye.config.ConfigMapping;
import java.nio.file.Path;
import java.util.Optional;
import java.util.Set;

/**
 * The price book's settings; its database is DatabaseConfig's. Without a webhook key or memory store the
 * server takes no price runs.
 */
@ConfigMapping(prefix = "mealpal.prices")
public interface PricesConfig {

    /** The stores the price checker covers, by the app's store ids. */
    Set<String> stores();

    /** The sites a price may come from; their subdomains count too. */
    Set<String> sourceHosts();

    /** The memory store the price checker writes to, from anthropic/claude-lock.json after `ant apply`. */
    Optional<String> memoryStoreId();

    /** On a developer's machine: a folder of price reports to use instead of the memory store. */
    Optional<Path> reportsDir();

    /** The signing key (whsec_...) of the Console webhook that posts session events to /webhooks/anthropic. */
    Optional<String> webhookKey();
}
