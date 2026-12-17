package br.comunidade.dracma._2_infrastructure.importing;

import br.comunidade.dracma._0_context.importing.model.ParsedDocument;
import lombok.val;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Locale;
import java.util.stream.Stream;

import static org.junit.jupiter.api.Assertions.fail;

/**
 * Reads, with the readers of this project, the invented statements the Zig port ({@code zdracma}) keeps as fixtures
 * ({@code -Dzig.statements=<module/domain/src/test/fixtures>}) and writes the lines read, in the format of its {@code .expected}
 * files, to {@code -Dzig.readers=<dir>} (one {@code <name>.txt} for each file). Without the first property the test does nothing.
 * Invoices are not read by this project and are skipped. The files hold invented data only.
 */
class ZigReadersTest {

    @Test
    void writesTheLinesOfTheInventedStatements() throws IOException {
        val from = System.getProperty("zig.statements");
        Assumptions.assumeTrue(from != null, "-Dzig.statements not given");
        val to = Path.of(System.getProperty("zig.readers", "target/zig-readers"));
        Files.createDirectories(to);
        val reader = new FileDocumentReader();
        val files = new ArrayList<Path>();
        try (Stream<Path> found = Files.list(Path.of(from))) {
            found.filter(path -> !path.getFileName().toString().contains("-invoice-"))
                    .filter(path -> path.toString().endsWith(".pdf") || path.toString().endsWith(".csv"))
                    .sorted().forEach(files::add);
        }
        for (val file : files) {
            val result = reader.read(Files.readAllBytes(file), null);
            val name = file.getFileName().toString().replaceAll("\\.(pdf|csv)$", "");
            val text = new StringBuilder();
            result.ifSuccess(document -> text.append(written(document))).ifFailure(error -> text.append("refused ").append(error.render()).append('\n'));
            Files.writeString(to.resolve(name + ".txt"), text.toString(), StandardCharsets.UTF_8);
        }
        if (files.isEmpty()) fail("no statements in " + from);
    }

    private static String written(ParsedDocument document) {
        val out = new StringBuilder();
        out.append(document.issuer().name().toLowerCase(Locale.ROOT)).append(' ').append(document.kind().name().toLowerCase(Locale.ROOT))
                .append(' ').append(document.account() == null ? "-" : document.account())
                .append(' ').append(document.from()).append(' ').append(document.to()).append(' ')
                .append(document.declared() == null ? "?" : document.declared().raw().movePointRight(2).longValueExact())
                .append(" - -\n");
        document.lines().forEach(line -> out.append(line.date()).append('|')
                .append(line.amount().raw().movePointRight(2).longValueExact()).append('|').append(line.name()).append('\n'));
        return out.toString();
    }
}
