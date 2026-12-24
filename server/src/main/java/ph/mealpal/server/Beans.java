package ph.mealpal.server;

import com.anthropic.client.AnthropicClient;
import com.anthropic.client.okhttp.AnthropicOkHttpClient;
import io.quarkus.runtime.Startup;
import jakarta.enterprise.inject.Disposes;
import jakarta.enterprise.inject.Instance;
import jakarta.enterprise.inject.Produces;
import jakarta.inject.Singleton;
import ph.mealpal.server.accounts.AccessTokens;
import ph.mealpal.server.accounts.Accounts;
import ph.mealpal.server.accounts.AccountsConfig;
import ph.mealpal.server.accounts.AccountsUnavailable;
import ph.mealpal.server.accounts.JdbcAccounts;
import ph.mealpal.server.accounts.SignIns;
import ph.mealpal.server.agent.AgentGateway;
import ph.mealpal.server.agent.AnthropicEvents;
import ph.mealpal.server.agent.ManagedPriceRuns;
import ph.mealpal.server.bank.MealBank;
import ph.mealpal.server.db.Database;
import ph.mealpal.server.db.DatabaseConfig;
import ph.mealpal.server.plan.PlanService;
import ph.mealpal.server.prices.JdbcPriceBook;
import ph.mealpal.server.prices.LocalPriceRuns;
import ph.mealpal.server.prices.NoPriceBook;
import ph.mealpal.server.prices.PriceBook;
import ph.mealpal.server.prices.PriceCollector;
import ph.mealpal.server.prices.PriceIntake;
import ph.mealpal.server.prices.PriceQuotes;
import ph.mealpal.server.prices.PriceRuns;
import ph.mealpal.server.prices.PricesConfig;
import ph.mealpal.server.stores.StoreMap;

/** Wires the plain domain classes into CDI. */
public class Beans {

    @Produces
    @Singleton
    MealBank mealBank() {
        return MealBank.fromClasspath("meal-bank.json");
    }

    @Produces
    @Singleton
    PlanService planService(AgentGateway gateway, MealBank bank, PriceBook book) {
        return new PlanService(gateway, bank, new PriceQuotes(bank, StoreMap.fromClasspath("stores.json"), book));
    }

    /**
     * Credentials resolve the way the `ant` CLI's do: ANTHROPIC_API_KEY when set (Cloud Run reads it
     * from Secret Manager), otherwise the profile from `ant auth login` on a dev machine.
     */
    @Produces
    @Singleton
    AnthropicClient anthropic() {
        return AnthropicOkHttpClient.fromEnv();
    }

    void close(@Disposes AnthropicClient client) {
        client.close();
    }

    @Produces
    @Singleton
    AnthropicEvents anthropicEvents(Instance<AnthropicClient> client, PricesConfig config) {
        return new AnthropicEvents(client::get, config.webhookKey());
    }

    /** Made at startup too, so a mistyped reports folder is heard of at once. */
    @Produces
    @Singleton
    @Startup
    PriceRuns priceRuns(Instance<AnthropicClient> client, PricesConfig config) {
        return config.reportsDir()
                .<PriceRuns>map(LocalPriceRuns::new)
                .orElseGet(() -> new ManagedPriceRuns(client::get, config.memoryStoreId()));
    }

    /** Made at startup, so a bad database URL stops a new revision from taking traffic. */
    @Produces
    @Singleton
    @Startup
    PriceBook priceBook(DatabaseConfig config) {
        return config.url()
                .<PriceBook>map(url -> new JdbcPriceBook(Database.dataSource(url)))
                .orElseGet(NoPriceBook::new);
    }

    @Produces
    @Singleton
    PriceCollector priceCollector(PriceRuns runs, MealBank bank, PricesConfig config, PriceBook book) {
        return new PriceCollector(runs, new PriceIntake(bank, config.stores(), config.sourceHosts()), book);
    }

    /** Made at startup, so accounts that are only half set up stop a new revision from taking traffic. */
    @Produces
    @Singleton
    @Startup
    SignIns signIns(AccountsConfig config, DatabaseConfig database) {
        if (config.issuer().isEmpty()) {
            return token -> {
                throw new AccountsUnavailable("mealpal.accounts.issuer is not set, so nobody can sign in.", null);
            };
        }
        if (database.url().isEmpty()) {
            throw new IllegalStateException(
                    "mealpal.accounts.issuer is set but mealpal.database.url is not: saved weeks need the database.");
        }
        return new AccessTokens(config.issuer().get());
    }

    /** Asked for only once a sign-in has been read, and {@link #signIns} reads none without a database. */
    @Produces
    @Singleton
    Accounts accounts(DatabaseConfig config) {
        return new JdbcAccounts(Database.dataSource(config.url().orElseThrow()));
    }
}
