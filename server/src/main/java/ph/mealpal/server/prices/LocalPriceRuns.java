package ph.mealpal.server.prices;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Optional;

/**
 * Price reports in a folder instead of the price checker's memory store, so the whole price book can
 * run on one machine without a paid agent run. The run called "first-try" is first-try.json.
 */
public final class LocalPriceRuns implements PriceRuns {

    private static final ZoneId MANILA = ZoneId.of("Asia/Manila");

    private final Path folder;

    public LocalPriceRuns(Path folder) {
        if (!Files.isDirectory(folder)) {
            throw new IllegalStateException("mealpal.prices.reports-dir is not a folder: " + folder.toAbsolutePath());
        }
        this.folder = folder;
    }

    @Override
    public Optional<PriceRun> find(String sessionId) {
        Path report = folder.resolve(sessionId + ".json");
        if (!sessionId.matches("[A-Za-z0-9_-]+") || !Files.isRegularFile(report)) {
            return Optional.empty();
        }
        try {
            LocalDate savedOn = Files.getLastModifiedTime(report).toInstant().atZone(MANILA).toLocalDate();
            return Optional.of(new PriceRun(sessionId, savedOn, Files.readString(report)));
        } catch (IOException e) {
            throw new UncheckedIOException("Could not read " + report, e);
        }
    }
}
