import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

import {
  DEFAULT_TREATMENT_CODES,
  MAX_IMPORT_ROWS,
  buildIssuesCsv,
  buildTreatmentAliases,
  normalizeRow,
  parseLensCsv,
  validateLensRows,
  type LensRowIssue,
} from "../src/utils/lensBatch.ts";

const HEADER = "type_of_lens,side_of_eye,treatments,SPH,CYL,ADD,QTE";

function csv(...rows: string[]): string {
  return [HEADER, ...rows].join("\r\n");
}

function validate(text: string) {
  const parsed = parseLensCsv(text);
  return {
    ...parsed,
    ...validateLensRows(parsed.rows, { validTreatmentCodes: DEFAULT_TREATMENT_CODES }),
  };
}

function messages(issues: LensRowIssue[]): string {
  return issues.map((issue) => issue.message).join(" | ");
}

void describe("parseLensCsv", () => {
  void it("parses the documented sample", () => {
    const parsed = parseLensCsv(
      csv(
        "UNIFOCAUX,UNIVERSAL,BLANC|BLUE CUT|HMC,+0.00,0,,1",
        "UNIFOCAUX,UNIVERSAL,BLANC|BLUE CUT|HMC,+0.00,-0.50,,2",
        "PROGRESSIF,LEFT,PHOTOGRAY|BLUE CUT|HMC,+0.25,,+1.00,3",
        "PROGRESSIF,RIGHT,PHOTOGRAY|BLUE CUT|HMC,+0.25,,+1.00,3",
      ),
    );

    assert.equal(parsed.isBlocked, false);
    assert.equal(parsed.errors.length, 0);
    assert.equal(parsed.rows.length, 4);
    assert.deepEqual(parsed.rows[2]?.values, {
      type_of_lens: "PROGRESSIF",
      side_of_eye: "LEFT",
      treatments: "PHOTOGRAY|BLUE CUT|HMC",
      sph: "+0.25",
      cyl: "",
      add: "+1.00",
      qte: "3",
    });
  });

  void it("parses a complete valid CSV", () => {
    const parsed = parseLensCsv(
      csv(
        "UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,0,,5",
        "PROGRESSIF,LEFT,PHOTOGRAY|HMC_BLUE,+1.25,,+2.00,2",
      ),
    );

    assert.equal(parsed.isBlocked, false);
    assert.equal(parsed.errors.length, 0);
    assert.equal(parsed.rows.length, 2);
    assert.equal(parsed.rows[0]?.line, 2);
    assert.equal(parsed.rows[1]?.line, 3);

    const result = validateLensRows(parsed.rows, {
      validTreatmentCodes: DEFAULT_TREATMENT_CODES,
    });
    assert.equal(result.errors.length, 0);
    assert.equal(result.warnings.length, 0);
    assert.equal(result.validRows[0]?.lensType, "UNIFOCAL");
    assert.equal(result.validRows[0]?.cylinder, 0);
    assert.equal(result.validRows[1]?.lensType, "PROGRESSIF");
    assert.equal(result.validRows[1]?.cylinder, null);
    assert.deepEqual(result.validRows[1]?.treatmentCodes, ["PHOTOGRAY", "HMC_BLUE"]);
  });

  void it("normalizes decimal commas, spaces and lower-case codes", () => {
    const parsed = parseLensCsv(
      ` TYPE_OF_LENS , SIDE_OF_EYE ,TREATMENTS,SPH,CYL,ADD,QTE \r\n progRessiF ," left "," photogray | blue_cut ","+1,25","-0,50","+2,00",2`,
    );

    assert.equal(parsed.isBlocked, false);
    const row = parsed.rows[0];
    assert.ok(row);
    assert.equal(row.values.type_of_lens, "PROGRESSIF");
    assert.equal(row.values.side_of_eye, "LEFT");
    assert.equal(row.values.sph, "+1.25");
    assert.equal(row.values.cyl, "-0.50");
    assert.equal(row.values.add, "+2.00");
    assert.equal(row.values.treatments, "PHOTOGRAY | BLUE_CUT");
  });

  void it("handles quoted cells and skips empty lines", () => {
    const parsed = parseLensCsv(
      `${HEADER}\r\n\r\n"UNIFOCAUX","UNIVERSAL","BLUE_CUT","-2.00","","","5"\r\n   \r\n`,
    );

    assert.equal(parsed.rows.length, 1);
    assert.equal(parsed.rows[0]?.line, 3);
    assert.equal(parsed.rows[0]?.values.sph, "-2.00");
    assert.equal(parsed.errors.length, 0);
  });

  void it("blocks the import when a header is missing", () => {
    const missing = parseLensCsv(
      "type_of_lens,side_of_eye,treatments,SPH,CYL,ADD\r\nUNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,,,5",
    );

    assert.equal(missing.isBlocked, true);
    assert.equal(missing.rows.length, 0);
    assert.match(messages(missing.errors), /« QTE » est absente ou mal orthographiée/);
  });

  void it("blocks the import when headers are swapped", () => {
    const swapped = parseLensCsv(
      "type_of_lens,side_of_eye,treatments,CYL,SPH,ADD,QTE\r\nUNIFOCAUX,UNIVERSAL,BLUE_CUT,0,-2.00,,5",
    );

    assert.equal(swapped.isBlocked, true);
    assert.match(messages(swapped.errors), /« SPH » est absente ou mal orthographiée/);
  });

  void it("blocks the import when the file has too many rows", () => {
    const line = "UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,,,1";
    const text = csv(...Array.from({ length: MAX_IMPORT_ROWS + 1 }, () => line));

    const result = parseLensCsv(text);
    assert.equal(result.isBlocked, true);
    assert.match(messages(result.errors), new RegExp(`plus de ${MAX_IMPORT_ROWS} lignes`));
  });

  void it("rejects a real extra column", () => {
    const parsed = parseLensCsv(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,,,1,2"));
    assert.equal(parsed.rows.length, 0);
    assert.equal(parsed.errors[0]?.column, "ligne");
  });

  void it("accepts an unquoted decimal comma in a number cell", () => {
    const parsed = parseLensCsv(
      csv(
        "UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2,25,,,1",
        "UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,-1,50,,3",
        "PROGRESSIF,LEFT,PHOTOGRAY,+0.25,,+1,75,2",
      ),
    );

    assert.equal(parsed.errors.length, 0);
    assert.equal(parsed.rows.length, 3);
    assert.equal(parsed.rows[0]?.values.sph, "-2.25");
    assert.equal(parsed.rows[1]?.values.cyl, "-1.50");
    assert.equal(parsed.rows[2]?.values.add, "+1.75");
    assert.equal(parsed.rows[2]?.values.qte, "2");

    const result = validateLensRows(parsed.rows, { validTreatmentCodes: DEFAULT_TREATMENT_CODES });
    assert.equal(result.errors.length, 0);
    assert.equal(result.validRows[0]?.sphere, -2.25);
    assert.equal(result.validRows[1]?.cylinder, -1.5);
    assert.equal(result.validRows[2]?.addition, 1.75);
  });

  void it("accepts a semicolon file with a trailing separator", () => {
    const parsed = parseLensCsv(
      [
        "type_of_lens;side_of_eye;treatments;SPH;CYL;ADD;QTE;",
        "UNIFOCAUX;UNIVERSAL;BLANC | BLUE CUT | HMC; +0.00;  -0.00;;1;",
        "PROGRESSIF;LEFT;PHOTOGRAY HMC GREEN; +0.25 ;; +1.00;3;",
      ].join("\r\n"),
    );

    assert.equal(parsed.isBlocked, false);
    assert.equal(parsed.errors.length, 0);
    assert.equal(parsed.rows.length, 2);
    assert.equal(parsed.rows[0]?.values.type_of_lens, "UNIFOCAUX");
    assert.equal(parsed.rows[0]?.values.sph, "+0.00");
    assert.equal(parsed.rows[0]?.values.cyl, "-0.00");
    assert.equal(parsed.rows[0]?.values.qte, "1");
    assert.equal(parsed.rows[1]?.values.type_of_lens, "PROGRESSIF");
    assert.equal(parsed.rows[1]?.values.add, "+1.00");
  });

  void it("ignores a stray LEFT/RIGHT cell after QTE", () => {
    const parsed = parseLensCsv(
      [
        "type_of_lens;side_of_eye;treatments;SPH;CYL;ADD;QTE;",
        'PROGRESSIF;LEFT;PHOTOGRAY|BLUE CUT|HMC;" +0.25 ";"";" +1.00";3;RIGHT',
        'UNIFOCAUX;UNIVERSAL;WHITE|HMC GREEN;" +1.50";" -0.00";"";1;',
      ].join("\r\n"),
    );

    assert.equal(parsed.isBlocked, false);
    assert.equal(parsed.errors.length, 0);
    assert.equal(parsed.rows.length, 2);
    assert.equal(parsed.rows[0]?.values.side_of_eye, "LEFT");
    assert.equal(parsed.rows[0]?.values.qte, "3");
  });
});

void describe("validateLensRows", () => {
  void it("turns +0.00 and -0.00 into 0", () => {
    const plus = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,+0.00,,,1"));
    assert.equal(plus.validRows[0]?.sphere, 0);
    assert.equal(Object.is(plus.validRows[0]?.sphere, -0), false);

    const minus = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-0.00,,,1"));
    assert.equal(minus.validRows[0]?.sphere, 0);
    assert.equal(Object.is(minus.validRows[0]?.sphere, -0), false);
  });

  void it("keeps CYL empty as null", () => {
    const result = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,,,1"));
    assert.equal(result.errors.length, 0);
    assert.equal(result.validRows[0]?.cylinder, null);
  });

  void it("rejects a sphere out of range", () => {
    const result = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-41.00,,,5"));

    assert.equal(result.validRows.length, 0);
    assert.equal(result.errors[0]?.line, 2);
    assert.equal(result.errors[0]?.column, "sph");
    assert.match(result.errors[0]?.message ?? "", /sphère doit être un nombre entre -40 et \+40/);
  });

  void it("rejects a cylinder out of range", () => {
    const result = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,21.00,,5"));

    assert.equal(result.validRows.length, 0);
    assert.equal(result.errors[0]?.column, "cyl");
  });

  void it("rejects a cylinder for PROGRESSIF", () => {
    const result = validate(csv("PROGRESSIF,LEFT,PHOTOGRAY,+1.25,-0.50,+2.00,2"));

    assert.equal(result.validRows.length, 0);
    assert.equal(result.errors[0]?.column, "cyl");
    assert.match(result.errors[0]?.message ?? "", /cylindre doit être vide/);
  });

  void it("requires UNIVERSAL for UNIFOCAUX", () => {
    const result = validate(csv("UNIFOCAUX,LEFT,BLUE_CUT,-2.00,,,5"));

    assert.equal(result.validRows.length, 0);
    assert.equal(result.errors[0]?.column, "side_of_eye");
  });

  void it("requires LEFT or RIGHT for PROGRESSIF", () => {
    const result = validate(csv("PROGRESSIF,UNIVERSAL,PHOTOGRAY,+1.25,,+2.00,2"));

    assert.equal(result.validRows.length, 0);
    assert.equal(result.errors[0]?.column, "side_of_eye");
  });

  void it("rejects an unknown lens type", () => {
    const result = validate(csv("BIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,,,5"));
    assert.equal(result.validRows.length, 0);
    assert.equal(result.errors[0]?.column, "type_of_lens");
  });

  void it("requires a positive addition for PROGRESSIF", () => {
    const result = validate(csv("PROGRESSIF,LEFT,PHOTOGRAY,+1.25,,,2"));

    assert.equal(result.validRows.length, 0);
    assert.equal(result.errors[0]?.column, "add");
  });

  void it("forbids an addition for a non progressive lens", () => {
    const result = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,,2.00,5"));

    assert.equal(result.validRows.length, 0);
    assert.equal(result.errors[0]?.column, "add");
  });

  void it("rejects a negative or decimal quantity", () => {
    const negative = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,,,-1"));
    assert.equal(negative.validRows.length, 0);
    assert.equal(negative.errors[0]?.column, "qte");

    const decimal = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,,,2.5"));
    assert.equal(decimal.validRows.length, 0);
    assert.equal(decimal.errors[0]?.column, "qte");

    const zero = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-2.00,,,0"));
    assert.equal(zero.validRows.length, 1);
    assert.equal(zero.validRows[0]?.quantity, 0);
  });

  void it("rejects an unknown treatment code", () => {
    const result = validate(csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT|NOPE,-2.00,,,5"));

    assert.equal(result.validRows.length, 0);
    assert.equal(result.errors[0]?.column, "treatments");
    assert.match(result.errors[0]?.message ?? "", /« NOPE » n'existe pas/);
  });

  void it("accepts an empty treatment list", () => {
    const result = validate(csv("UNIFOCAUX,UNIVERSAL,,-2.00,,,5"));

    assert.equal(result.errors.length, 0);
    assert.deepEqual(result.validRows[0]?.treatmentCodes, []);
  });

  void it("maps a code written with separators to the database code", () => {
    const result = validate(csv("UNIFOCAUX,UNIVERSAL,PHOTO_GRAY|BLUE CUT,-2.00,,,5"));

    assert.equal(result.errors.length, 0);
    assert.deepEqual(result.validRows[0]?.treatmentCodes, ["PHOTOGRAY", "BLUE_CUT"]);
  });

  void it("splits treatments separated by commas inside a quoted cell", () => {
    const result = validate(csv('UNIFOCAUX,UNIVERSAL,"BLANC,BLUE CUT,HMC",-2.00,,,5'));

    assert.equal(result.errors.length, 0);
    assert.deepEqual(result.validRows[0]?.treatmentCodes, ["WHITE", "BLUE_CUT", "HMC"]);
  });

  void it("splits space-separated treatment labels", () => {
    const result = validate(
      csv(
        "UNIFOCAUX,UNIVERSAL,BLANC | BLUE CUT | HMC_BLUE,-2.00,,,1",
        "UNIFOCAUX,UNIVERSAL,PHOTOGRAY HMC GREEN,-2.00,,,1",
      ),
    );

    assert.equal(result.errors.length, 0);
    assert.deepEqual(result.validRows[0]?.treatmentCodes, ["WHITE", "BLUE_CUT", "HMC_BLUE"]);
    assert.deepEqual(result.validRows[1]?.treatmentCodes, ["PHOTOGRAY", "HMC_GREEN"]);
  });

  void it("recognizes the CSV labels with database labels and aliases", () => {
    const treatments = [
      { code: "PHOTOGRAY", label: "Photogray", aliases: [] },
      { code: "WHITE", label: "Blanc", aliases: ["BLANC"] },
      { code: "BLUE_CUT", label: "Blue Cut", aliases: ["BLUE CUT"] },
      { code: "HMC_GREEN", label: "HMC Green", aliases: ["HMC GREEN"] },
      { code: "HMC", label: "HMC", aliases: ["HMC"] },
      { code: "ASP", label: "ASP", aliases: ["ASP"] },
      { code: "SHMC", label: "SHMC", aliases: ["SHMC"] },
    ];
    const parsed = parseLensCsv(
      [
        "type_of_lens;side_of_eye;treatments;SPH;CYL;ADD;QTE;",
        "UNIFOCAUX;UNIVERSAL;BLANC | BLUE CUT | HMC;+0.00;-0.00;;1;",
        "UNIFOCAUX;UNIVERSAL;BLUE CUT ASP SHMC LENS;-0.25;-0.00;;1;",
        "PROGRESSIF;LEFT;PHOTOGRAY HMC GREEN;+0.25;;+1.00;1;",
        "UNIFOCAUX;UNIVERSAL;WHITE HMC GREEN;+1.50;-0.00;;1;",
      ].join("\r\n"),
    );
    const result = validateLensRows(parsed.rows, {
      validTreatmentCodes: treatments.map(({ code }) => code),
      treatmentAliases: buildTreatmentAliases(treatments),
    });

    assert.equal(result.errors.length, 0);
    assert.deepEqual(result.validRows[0]?.treatmentCodes, ["WHITE", "BLUE_CUT", "HMC"]);
    assert.deepEqual(result.validRows[1]?.treatmentCodes, ["BLUE_CUT", "ASP", "SHMC"]);
    assert.deepEqual(result.validRows[2]?.treatmentCodes, ["PHOTOGRAY", "HMC_GREEN"]);
    assert.deepEqual(result.validRows[3]?.treatmentCodes, ["WHITE", "HMC_GREEN"]);
  });

  void it("warns on a duplicate line and keeps the summed quantity", () => {
    const result = validate(
      csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-3.00,,,2", "UNIFOCAUX,UNIVERSAL,BLUE_CUT,-3.00,,,3"),
    );

    assert.equal(result.errors.length, 0);
    assert.equal(result.validRows.length, 2);
    assert.equal(result.warnings.length, 2);
    assert.equal(result.warnings[0]?.line, 2);
    assert.equal(result.warnings[1]?.line, 3);
    assert.match(result.warnings[0]?.message ?? "", /5 au total/);
    assert.equal((result.validRows[0]?.quantity ?? 0) + (result.validRows[1]?.quantity ?? 0), 5);
  });

  void it("treats different treatment sets as different products", () => {
    const result = validate(
      csv("UNIFOCAUX,UNIVERSAL,BLUE_CUT,-3.00,,,2", "UNIFOCAUX,UNIVERSAL,HMC_BLUE,-3.00,,,3"),
    );

    assert.equal(result.warnings.length, 0);
    assert.equal(result.validRows.length, 2);
  });

  void it("covers the sample fixture: valid lines and deliberate errors", () => {
    const text = readFileSync(new URL("./fixtures/lens-batch-sample.csv", import.meta.url), "utf8");
    const result = validate(text);

    assert.equal(result.isBlocked, false);
    assert.equal(result.validRows.length, 8);
    assert.equal(result.warnings.length, 2);
    assert.equal(result.errors.length > 0, true);
    assert.equal(
      result.validRows.some((row) => row.lensType === "PROGRESSIF" && row.addition === 1),
      true,
    );
  });
});

void describe("normalizeRow", () => {
  void it("normalizes a raw record", () => {
    assert.deepEqual(
      normalizeRow({
        type_of_lens: " unifocaux ",
        side_of_eye: " universal",
        treatments: " photogray | hmc_blue ",
        sph: " +0,00",
        cyl: " -0,50",
        add: "",
        qte: " 4 ",
      }),
      {
        type_of_lens: "UNIFOCAUX",
        side_of_eye: "UNIVERSAL",
        treatments: "PHOTOGRAY | HMC_BLUE",
        sph: "+0.00",
        cyl: "-0.50",
        add: "",
        qte: "4",
      },
    );
  });
});

void describe("buildIssuesCsv", () => {
  void it("writes a quoted CSV report", () => {
    const report = buildIssuesCsv([
      { line: 4, column: "sph", message: 'Ligne 4 : la sphère est obligatoire, "vérifiez".' },
    ]);

    assert.match(report, /^ligne,colonne,message\r\n/);
    assert.match(report, /"4","Sphère","Ligne 4 : la sphère est obligatoire, ""vérifiez""\."/);
  });
});
