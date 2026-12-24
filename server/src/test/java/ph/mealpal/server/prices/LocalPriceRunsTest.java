package ph.mealpal.server.prices;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.FileTime;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class LocalPriceRunsTest {

    @TempDir
    Path dir;

    @Test
    void aRunIsAFileNamedAfterItDatedInManilaWhenItWasSaved() throws IOException {
        Path file = Files.writeString(dir.resolve("first-try.json"), "{\"prices\": []}");
        Files.setLastModifiedTime(file, FileTime.from(Instant.parse("2026-11-22T17:30:00Z")));
        assertEquals(Optional.of(new PriceRun("first-try", LocalDate.of(2026, 11, 23), "{\"prices\": []}")),
                new LocalPriceRuns(dir).find("first-try"));
    }

    @Test
    void aNameWithNoFileIsNoRun() {
        assertEquals(Optional.empty(), new LocalPriceRuns(dir).find("sesn_planner"));
    }

    @Test
    void aNameCannotReachOutsideTheFolder() throws IOException {
        Path inside = Files.createDirectory(dir.resolve("reports"));
        Files.writeString(dir.resolve("secret.json"), "{}");
        assertEquals(Optional.empty(), new LocalPriceRuns(inside).find("../secret"));
    }

    @Test
    void aFolderThatIsNotThereIsAMistakeNotAnEmptyOne() {
        assertThrows(IllegalStateException.class, () -> new LocalPriceRuns(dir.resolve("typo")));
    }
}
