package br.comunidade.dracma._1_application;

import br.commons.cdi.Context;
import br.commons.chrono.Time;
import br.commons.money.MonetaryAmount;
import br.comunidade.dracma._0_context.accounting.model.Account;
import br.comunidade.dracma._0_context.accounting.model.Statement;
import br.comunidade.dracma._0_context.accounting.model.Transaction;
import br.comunidade.dracma._0_context.accounting.usecase.InstallmentPlan;
import br.comunidade.dracma._0_context.accounting.usecase.StatementUseCase;
import br.comunidade.dracma._0_context.accounting.usecase.TransactionCreateSpec;
import br.comunidade.dracma._0_context.accounting.usecase.TransactionUseCase;
import br.comunidade.dracma._1_application.model.EvolutionReport;
import br.comunidade.dracma._1_application.model.NetWorthReport;
import br.comunidade.dracma._1_application.usecase.NetWorthUseCase;
import br.comunidade.dracma._1_application.usecase.ReportUseCase;
import br.comunidade.dracma._2_infrastructure.web.jquery.api.installments.Plan;
import lombok.val;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.Year;
import java.time.YearMonth;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

import static br.comunidade.dracma.support.Types.accountType;

/**
 * Records, for the Zig port of the domain ({@code zdracma}), what this implementation answers on an invented book: the
 * statements, the installments, the evolution of income and expenses and the net worth. The Zig tests read the file and build
 * the same book from its {@code tx} lines. Nothing here is real data. The file goes to {@code -Dzig.fixture=path}, by default
 * {@code target/zig-fixture/ledger.txt}; the copy that Zig reads is {@code module/domain/src/test/fixtures/java/ledger.txt}.
 * Fields are separated by a tab.
 */
class ZigFixtureTest extends AbstractUseCaseTest {

    private record Entry(String description, LocalDate day, boolean realized, int installments, String from, String to, long cents) {}

    /** The book: the key of an account, from where, to where, the way a Zig test writes it. */
    private static final List<Entry> BOOK = List.of(
            new Entry("Salario-2025-12", LocalDate.of(2025, 12, 20), true, 0, "salary", "bank_a", 300_000),
            new Entry("Salario-2026-10", LocalDate.of(2026, 10, 5), true, 0, "salary", "bank_a", 500_000),
            new Entry("Salario-2026-11", LocalDate.of(2026, 11, 5), true, 0, "salary", "bank_a", 500_000),
            new Entry("Salario-2026-12", LocalDate.of(2026, 12, 5), true, 0, "salary", "bank_a", 500_000),
            new Entry("Salario-2027-01", LocalDate.of(2027, 1, 5), false, 0, "salary", "bank_a", 500_000),
            new Entry("Aluguel-2026-10", LocalDate.of(2026, 10, 10), true, 0, "bank_a", "rent", 150_000),
            new Entry("Aluguel-2026-11", LocalDate.of(2026, 11, 10), true, 0, "bank_a", "rent", 150_000),
            new Entry("Aluguel-2026-12", LocalDate.of(2026, 12, 10), true, 0, "bank_a", "rent", 150_000),
            new Entry("Aluguel-2027-01", LocalDate.of(2027, 1, 10), false, 0, "bank_a", "rent", 150_000),
            new Entry("Mercado-2026-11", LocalDate.of(2026, 11, 15), true, 0, "bank_a", "market", 23_456),
            new Entry("Mercado-2026-12", LocalDate.of(2026, 12, 18), true, 0, "bank_a", "market", 31_010),
            new Entry("Mercado-2027-01", LocalDate.of(2027, 1, 12), false, 0, "bank_a", "market", 9_000),
            new Entry("Jogo-2026-03", LocalDate.of(2026, 3, 8), true, 0, "bank_b", "games", 5_990),
            new Entry("Cartao-3x", LocalDate.of(2026, 11, 20), true, 3, "card", "market", 10_000),
            new Entry("Cartao-10x", LocalDate.of(2026, 10, 25), true, 10, "card", "games", 100_000),
            new Entry("Fatura-2026-12", LocalDate.of(2026, 12, 12), true, 0, "bank_a", "card", 40_000),
            new Entry("Transferencia", LocalDate.of(2026, 12, 20), true, 0, "bank_a", "bank_b", 80_000),
            new Entry("Planejado-cartao", LocalDate.of(2027, 1, 3), false, 0, "card", "rent", 12_000));

    @Test
    void recordsWhatTheJavaAnswers() throws IOException {
        val keys = new LinkedHashMap<String, Account>();
        val groups = new LinkedHashMap<String, Account>();
        val banks = create(accountType("ASSET"), root(accountType("ASSET")), "Contas Bancárias");
        keys.put("bank_a", create(accountType("BANK"), banks, "Banco A"));
        keys.put("bank_b", create(accountType("BANK"), banks, "Banco B"));
        groups.put("banks", banks);
        val cards = create(accountType("LIABILITY"), root(accountType("LIABILITY")), "Cartões de Crédito");
        keys.put("card", create(accountType("CREDIT"), cards, "BTG"));
        groups.put("cards", cards);
        val housing = create(accountType("EXPENSE"), root(accountType("EXPENSE")), "Moradia");
        keys.put("market", create(accountType("EXPENSE"), housing, "Supermercado"));
        keys.put("rent", create(accountType("EXPENSE"), housing, "Aluguel"));
        groups.put("housing", housing);
        val leisure = create(accountType("EXPENSE"), root(accountType("EXPENSE")), "Lazer");
        keys.put("games", create(accountType("EXPENSE"), leisure, "Jogos"));
        groups.put("leisure", leisure);
        val work = create(accountType("INCOME"), root(accountType("INCOME")), "Trabalho");
        groups.put("work", work);
        keys.put("salary", create(accountType("INCOME"), work, "Salário"));

        val out = new ArrayList<String>();
        val today = LocalDate.now();
        out.add("today\t" + today);
        for (val e : BOOK) {
            val plan = e.installments() > 0 ? new InstallmentPlan(e.installments()) : null;
            accepted(create(new TransactionCreateSpec(
                    null, e.description(), Time.millis(e.day()), null, e.realized(), plan,
                    splits(keys.get(e.from()), keys.get(e.to()), e.cents() / 100.0))));
            out.add(String.join("\t", "tx", e.description(), e.day().toString(), e.realized() ? "1" : "0",
                    "" + e.installments(), e.from(), e.to(), "" + e.cents()));
        }
        val names = new LinkedHashMap<java.util.UUID, String>();
        keys.forEach((key, account) -> names.put(account.identity(), key));
        groups.forEach((key, account) -> names.put(account.identity(), key));
        val namer = new Namer(names);

        statements(out, keys, namer);
        installments(out);
        evolution(out, keys, namer, today);
        netWorth(out, keys, namer);

        val target = Path.of(System.getProperty("zig.fixture", "target/zig-fixture/ledger.txt"));
        Files.createDirectories(target.getParent());
        Files.writeString(target, String.join("\n", out) + "\n", StandardCharsets.UTF_8);
    }

    /** The key of an account, or its type for a root. */
    private record Namer(Map<java.util.UUID, String> names) {
        String of(Account account) {
            if (account.parent() == null) return "root:" + account.type().code();
            return names.getOrDefault(account.identity(), "group:" + account.type().code());
        }

        String of(List<Account> accounts) {
            return accounts.stream().map(this::of).sorted().collect(Collectors.joining("|"));
        }
    }

    private static long cents(MonetaryAmount amount) { return amount.raw().movePointRight(2).longValueExact(); }

    private void statements(List<String> out, Map<String, Account> keys, Namer namer) {
        val use = Context.get(StatementUseCase.class);
        for (val key : List.of("bank_a", "bank_b", "card")) {
            for (val month : List.of(YearMonth.of(2026, 3), YearMonth.of(2026, 10), YearMonth.of(2026, 11), YearMonth.of(2026, 12),
                    YearMonth.of(2027, 1), YearMonth.of(2027, 2), YearMonth.of(2027, 5))) {
                statement(out, key, month.toString(), accepted(use.statement(keys.get(key), month)), namer);
            }
            statement(out, key, "2026", accepted(use.statement(keys.get(key), Year.of(2026))), namer);
            statement(out, key, "2027", accepted(use.statement(keys.get(key), Year.of(2027))), namer);
        }
        for (val key : List.of("market", "salary")) {
            out.add(String.join("\t", "refused", key, use.statement(keys.get(key), YearMonth.of(2026, 10)).isFailure() ? "1" : "0"));
        }
    }

    private void statement(List<String> out, String key, String period, Statement s, Namer namer) {
        out.add(String.join("\t", "statement", key, period, s.first().toString(), s.last().toString(),
                "" + cents(s.opening()), "" + cents(s.pending()), "" + cents(s.increases()), "" + cents(s.decreases()),
                "" + cents(s.closing()), "" + s.lines().size()));
        for (Transaction line : s.lines()) {
            out.add(String.join("\t", "line", line.description(), line.date().toString(), "" + cents(s.value(line)),
                    "" + cents(s.value(line, true)), line.realized() ? "1" : "0", namer.of(s.counterparts(line))));
        }
    }

    private void installments(List<String> out) {
        val all = Context.get(TransactionUseCase.class).installments();
        for (var month = YearMonth.of(2026, 9); !month.isAfter(YearMonth.of(2027, 8)); month = month.plusMonths(1)) {
            val plans = Plan.of(all, month);
            out.add(String.join("\t", "installments", month.toString(), "" + plans.size(), "" + cents(Plan.total(plans)),
                    "" + cents(Plan.remaining(plans))));
            for (val plan : plans.values()) {
                out.add(String.join("\t", "plan", plan.label(), "" + cents(plan.value()), plan.realized() ? "1" : "0"));
            }
        }
    }

    private void evolution(List<String> out, Map<String, Account> keys, Namer namer, LocalDate today) {
        val use = Context.get(ReportUseCase.class);
        out.add("evolution-span\t" + use.evolution(YearMonth.of(2026, 10), 0).isFailure());
        for (val planned : List.of(false, true)) {
            val report = accepted(use.evolution(YearMonth.of(2026, 10), 4, planned));
            out.add(String.join("\t", "evolution", "" + planned, "" + report.elapsed(), join(report.revenue())));
            for (val row : report.rows()) {
                out.add(String.join("\t", "erow", namer.of(row.account()), join(row.values()), "" + cents(row.total()),
                        "" + cents(row.average(report.elapsed()))));
            }
            for (val key : List.of("market", "rent", "games", "salary")) {
                out.add(String.join("\t", "entries", "" + planned, key, "" + report.months().size()));
                for (val entry : use.entries(keys.get(key), YearMonth.of(2026, 10), YearMonth.of(2027, 1), planned)) {
                    out.add(String.join("\t", "entry", entry.description(), entry.date().toString(), "" + cents(entry.amount()),
                            entry.realized() ? "1" : "0"));
                }
            }
            out.add("years\t" + planned + "\t" + use.years(planned).stream().map(String::valueOf).collect(Collectors.joining(",")));
        }
    }

    private void netWorth(List<String> out, Map<String, Account> keys, Namer namer) {
        val use = Context.get(NetWorthUseCase.class);
        out.add("networth-span\t" + use.netWorth(YearMonth.of(2026, 10), 0).isFailure());
        for (val span : List.of(4, 1)) {
            NetWorthReport report = accepted(use.netWorth(YearMonth.of(2026, 10), span));
            out.add(String.join("\t", "networth", "" + span, "" + cents(report.previousNetWorth()), join(report.netWorth()),
                    report.years().stream().map(String::valueOf).collect(Collectors.joining(","))));
            for (val row : report.rows()) {
                out.add(String.join("\t", "nrow", namer.of(row.account()), row.liability() ? "1" : "0", "" + cents(row.change())));
                for (val month : row.months()) {
                    out.add(String.join("\t", "nmonth", "" + cents(month.previous()), "" + cents(month.captured()),
                            "" + cents(month.amortized()), "" + cents(month.balance())));
                }
            }
        }
        for (val key : List.of("bank_a", "bank_b", "card", "market")) {
            for (val last : List.of(YearMonth.of(2026, 11), YearMonth.of(2027, 1))) {
                val lines = use.lines(keys.get(key), YearMonth.of(2026, 10), last);
                out.add(String.join("\t", "nlines", key, last.toString(), "" + lines.size()));
                for (val line : lines) {
                    out.add(String.join("\t", "nline", line.transaction().description(), line.transaction().date().toString(),
                            "" + cents(line.value()), namer.of(line.counterparts())));
                }
            }
        }
        for (val group : List.of("Cartões de Crédito")) {
            val account = findByName(accountType("LIABILITY"), group);
            val lines = use.lines(account, YearMonth.of(2026, 10), YearMonth.of(2027, 1));
            out.add(String.join("\t", "nlines", "cards", "2027-01", "" + lines.size()));
            for (val line : lines) {
                out.add(String.join("\t", "nline", line.transaction().description(), line.transaction().date().toString(),
                        "" + cents(line.value()), namer.of(line.counterparts())));
            }
        }
    }

    private static String join(List<MonetaryAmount> values) {
        return values.stream().map(value -> "" + cents(value)).collect(Collectors.joining(","));
    }
}
