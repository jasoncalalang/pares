package ph.mealpal.server.prices;

import java.util.List;
import java.util.Optional;
import org.jboss.logging.Logger;
import ph.mealpal.server.prices.Observation.Status;

/** Takes a finished run of the price checker into the price book: reads its report, checks it, records it. */
public final class PriceCollector {

    private static final Logger LOG = Logger.getLogger(PriceCollector.class);

    public enum Result { RECORDED, ALREADY_RECORDED, NOT_A_PRICE_RUN, UNREADABLE }

    private final PriceRuns runs;
    private final PriceIntake intake;
    private final PriceBook book;

    public PriceCollector(PriceRuns runs, PriceIntake intake, PriceBook book) {
        this.runs = runs;
        this.intake = intake;
        this.book = book;
    }

    /**
     * Collects what the session reported, once. Throws when the report or the book cannot be reached,
     * which is worth another try; a report that is not JSON never will be, so that is only logged.
     */
    public Result collect(String sessionId) {
        Optional<PriceRun> found = runs.find(sessionId);
        if (found.isEmpty()) {
            return Result.NOT_A_PRICE_RUN;
        }
        PriceRun run = found.get();
        PriceReport report;
        try {
            report = PriceReport.parse(run.report());
        } catch (IllegalArgumentException e) {
            LOG.errorf("Price run %s left no usable report: %s", sessionId, e.getMessage());
            return Result.UNREADABLE;
        }
        List<Observation> checked = intake.check(report, run.runOn(), book.currentUnitPrices());
        if (!book.record(sessionId, run.runOn(), checked)) {
            return Result.ALREADY_RECORDED;
        }
        LOG.infof("Price run %s of %s: %d accepted, %d held, %d rejected", sessionId, run.runOn(),
                count(checked, Status.ACCEPTED), count(checked, Status.HELD), count(checked, Status.REJECTED));
        return Result.RECORDED;
    }

    private static long count(List<Observation> checked, Status status) {
        return checked.stream().filter(o -> o.status() == status).count();
    }
}
