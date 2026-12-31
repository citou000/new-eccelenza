import Papa from "papaparse";

import type { LensCategory, SideOfEye } from "@/types/lens.types";

/**
 * Pure parsing and validation helpers for the lens stock CSV import.
 * No React and no Supabase here so the behaviour stays testable.
 *
 * CSV format (UTF-8, comma separated, header on line 1):
 * type_of_lens,side_of_eye,treatments,SPH,CYL,ADD,QTE
 */

export const LENS_CSV_COLUMNS = [
  "type_of_lens",
  "side_of_eye",
  "treatments",
  "sph",
  "cyl",
  "add",
  "qte",
] as const;

/** Header as written in the file, in the expected order. */
export const LENS_CSV_HEADERS = [
  "type_of_lens",
  "side_of_eye",
  "treatments",
  "SPH",
  "CYL",
  "ADD",
  "QTE",
] as const;

export type LensCsvColumn = (typeof LENS_CSV_COLUMNS)[number];
export type LensCsvValues = Record<LensCsvColumn, string>;

export type LensRowIssue = {
  /** File line number, header is line 1. */
  line: number;
  column: LensCsvColumn | "ligne";
  message: string;
};

export type LensCsvRow = {
  line: number;
  values: LensCsvValues;
};

export type LensCsvParseResult = {
  rows: LensCsvRow[];
  /** Blocking problems: a bad header, a bad file or too many lines. */
  errors: LensRowIssue[];
  isBlocked: boolean;
};

export type LensBatchRow = {
  line: number;
  /** Value stored in `lens_products.lens_type`. */
  lensType: string;
  sideOfEye: SideOfEye;
  sphere: number;
  /** Cylinder value, or null when the CYL cell is empty. */
  cylinder: number | null;
  addition: number | null;
  quantity: number;
  treatmentCodes: string[];
};

export type LensBatchValidation = {
  validRows: LensBatchRow[];
  errors: LensRowIssue[];
  warnings: LensRowIssue[];
};

export const MAX_IMPORT_ROWS = 5000;
export const MAX_IMPORT_FILE_BYTES = 2 * 1024 * 1024;

export const LENS_TYPES: readonly LensCategory[] = ["UNIFOCAUX", "PROGRESSIF"];

export const SIDE_OF_EYES: readonly SideOfEye[] = ["UNIVERSAL", "LEFT", "RIGHT"];

/** Test reference only: the live list comes from the `treatments` table. */
export const DEFAULT_TREATMENT_CODES = [
  "PHOTOGRAY",
  "PHOTOBRUN",
  "WHITE",
  "HMC_BLUE",
  "HMC_GREEN",
  "BLUE_CUT",
  "HMC",
  "ASP",
  "SHMC",
] as const;

export const LENS_CSV_TEMPLATE = `${LENS_CSV_HEADERS.join(",")}\r\nUNIFOCAUX,UNIVERSAL,BLUE_CUT,+0.00,,,1\r\nPROGRESSIF,LEFT,PHOTOGRAY|BLUE_CUT,+0.25,,+1.00,2\r\n`;

const DECIMAL_PATTERN = /^[+-]?\d+(?:\.\d+)?$/;
const INTEGER_PATTERN = /^[+-]?\d+$/;

export const COLUMN_LABELS: Record<LensCsvColumn | "ligne", string> = {
  ligne: "Ligne",
  type_of_lens: "Type",
  side_of_eye: "Œil",
  treatments: "Traitements",
  sph: "Sphère",
  cyl: "Cylindre",
  add: "Addition",
  qte: "Quantité",
};

function normalizeCell(value: string | undefined | null): string {
  return (value ?? "").replace(/^\uFEFF/, "").trim();
}

function normalizeNumberCell(value: string | undefined | null): string {
  return normalizeCell(value).replace(/,/g, ".");
}

/** Trims cells, turns decimal commas into dots and upper-cases the codes. */
export function normalizeRow(raw: Record<string, string | undefined>): LensCsvValues {
  return {
    type_of_lens: normalizeCell(raw["type_of_lens"]).toUpperCase(),
    side_of_eye: normalizeCell(raw["side_of_eye"]).toUpperCase(),
    treatments: normalizeCell(raw["treatments"]).toUpperCase(),
    sph: normalizeNumberCell(raw["sph"]),
    cyl: normalizeNumberCell(raw["cyl"]),
    add: normalizeNumberCell(raw["add"]),
    qte: normalizeCell(raw["qte"]),
  };
}

function isBlankRow(cells: string[]): boolean {
  return cells.every((cell) => normalizeCell(cell) === "");
}

/** Counts one delimiter outside quotes on the header line. */
function countDelimiter(line: string, delimiter: string): number {
  let count = 0;
  let inQuotes = false;
  for (const char of line) {
    if (char === '"') inQuotes = !inQuotes;
    else if (!inQuotes && char === delimiter) count += 1;
  }
  return count;
}

/** Accepts comma or semicolon files, depending on the header line. */
function detectDelimiter(content: string): "," | ";" {
  const headerLine = content.split(/\r?\n/, 1)[0] ?? "";
  return countDelimiter(headerLine, ";") > countDelimiter(headerLine, ",") ? ";" : ",";
}

/** `PHOTO_GRAY`, `Photo Gray` and `PHOTOGRAY` share the same key. */
export function treatmentKey(code: string): string {
  return code.toUpperCase().replace(/[^A-Z0-9]/g, "");
}

/** Words that describe the lens but are not a treatment (raw CSV labels). */
const IGNORED_TREATMENT_WORDS = new Set(["LENS"]);

/** Builds the alias map (code, label and aliases) for validateLensRows. */
export function buildTreatmentAliases(
  treatments: readonly { code: string; label?: string; aliases?: readonly string[] }[],
): Record<string, string> {
  const aliases: Record<string, string> = {};
  for (const treatment of treatments) {
    for (const candidate of [treatment.code, treatment.label ?? "", ...(treatment.aliases ?? [])]) {
      const key = treatmentKey(candidate);
      if (key !== "" && !(key in aliases)) aliases[key] = treatment.code.toUpperCase();
    }
  }
  return aliases;
}

export function parseLensCsv(text: string): LensCsvParseResult {
  const content = text.replace(/^\uFEFF/, "");

  const parsed = Papa.parse<string[]>(content, { delimiter: detectDelimiter(content) });
  const blockingError = parsed.errors.find(
    (error) => error.type === "Quotes" || error.type === "Delimiter",
  );

  if (blockingError) {
    return {
      rows: [],
      errors: [
        {
          line: (blockingError.row ?? 0) + 1,
          column: "ligne",
          message: `Le fichier CSV n'a pas pu être lu : ${blockingError.message}.`,
        },
      ],
      isBlocked: true,
    };
  }

  const [headerRow, ...dataRows] = parsed.data;

  if (!headerRow || isBlankRow(headerRow)) {
    return {
      rows: [],
      errors: [
        {
          line: 1,
          column: "ligne",
          message: "Le fichier CSV est vide ou son en-tête est absent.",
        },
      ],
      isBlocked: true,
    };
  }

  const actualHeaders = headerRow.map((cell) => normalizeCell(cell).toLowerCase());
  // A trailing separator ("...;QTE;") adds an empty header cell: ignore it.
  while (actualHeaders.length > 0 && actualHeaders[actualHeaders.length - 1] === "") {
    actualHeaders.pop();
  }
  const headerErrors: LensRowIssue[] = [];

  LENS_CSV_COLUMNS.forEach((column, index) => {
    if (actualHeaders[index] !== column) {
      headerErrors.push({
        line: 1,
        column,
        message: `En-tête invalide : la colonne « ${LENS_CSV_HEADERS[index]} » est absente ou mal orthographiée (colonne ${index + 1} attendue).`,
      });
    }
  });

  const extraHeaders = actualHeaders.slice(LENS_CSV_COLUMNS.length);
  if (headerErrors.length === 0 && extraHeaders.some((header) => header !== "")) {
    headerErrors.push({
      line: 1,
      column: "ligne",
      message: `En-tête invalide : des colonnes inattendues suivent « QTE ». L'ordre attendu est : ${LENS_CSV_HEADERS.join(",")}.`,
    });
  }

  if (headerErrors.length > 0) {
    return { rows: [], errors: headerErrors, isBlocked: true };
  }

  const rows: LensCsvRow[] = [];
  const structuralErrors: LensRowIssue[] = [];

  dataRows.forEach((cells, index) => {
    const line = index + 2;
    if (isBlankRow(cells)) return;

    const repairedCells = repairDecimalCommas(cells) ?? trimTrailingSideColumn(cells);
    if (!repairedCells) {
      structuralErrors.push({
        line,
        column: "ligne",
        message: `Ligne ${line} : trop de colonnes (${LENS_CSV_COLUMNS.length} attendues). Une virgule décimale doit être placée entre guillemets, par exemple "-2,25".`,
      });
      return;
    }

    const raw: Record<string, string | undefined> = {};
    LENS_CSV_COLUMNS.forEach((column, columnIndex) => {
      raw[column] = repairedCells[columnIndex];
    });

    rows.push({ line, values: normalizeRow(raw) });
  });

  if (rows.length + structuralErrors.length > MAX_IMPORT_ROWS) {
    return {
      rows: [],
      errors: [
        {
          line: 0,
          column: "ligne",
          message: `Le fichier contient plus de ${MAX_IMPORT_ROWS} lignes. Découpez-le en plusieurs imports.`,
        },
      ],
      isBlocked: true,
    };
  }

  return { rows, errors: structuralErrors, isBlocked: false };
}

/** Columns that can hold a decimal comma. */
const DECIMAL_COLUMNS = new Set<LensCsvColumn>(["sph", "cyl", "add"]);
const MERGED_DECIMAL_PATTERN = /^[+-]?\d+,\d+$/;

/**
 * Rebuilds a row with too many cells when the only cause is an unquoted decimal
 * comma in a number cell ("-2,25" read as "-2" + "25").
 * Returns null when the row cannot be rebuilt unambiguously.
 */
function repairDecimalCommas(cells: string[]): string[] | null {
  const target = LENS_CSV_COLUMNS.length;
  if (cells.length <= target) return cells;

  const results: string[][] = [];
  const walk = (index: number, out: string[]) => {
    if (results.length > 1) return;
    if (out.length === target) {
      const rest = cells.slice(index);
      if (rest.every((cell) => normalizeCell(cell) === "")) results.push(out);
      return;
    }
    if (index >= cells.length) return;
    walk(index + 1, [...out, cells[index]!]);
    const column = LENS_CSV_COLUMNS[out.length];
    if (
      column &&
      DECIMAL_COLUMNS.has(column) &&
      index + 1 < cells.length &&
      MERGED_DECIMAL_PATTERN.test(
        `${normalizeCell(cells[index])},${normalizeCell(cells[index + 1])}`,
      )
    ) {
      walk(index + 2, [...out, `${cells[index]},${cells[index + 1]}`]);
    }
  };
  walk(0, []);

  return results.length === 1 ? results[0]! : null;
}

/**
 * Some exports add a stray eye-side cell after QTE ("...;3;RIGHT").
 * It is ignored because QTE is already read and the cell is not reliable
 * (a LEFT row can carry RIGHT). Any other extra column is still rejected.
 */
function trimTrailingSideColumn(cells: string[]): string[] | null {
  const target = LENS_CSV_COLUMNS.length;
  if (cells.length <= target) return cells;
  const extras = cells.slice(target);
  if (extras.every((cell) => /^(LEFT|RIGHT)$/i.test(normalizeCell(cell)))) {
    return cells.slice(0, target);
  }
  return null;
}

function toNumber(value: string): number | null {
  if (!DECIMAL_PATTERN.test(value)) return null;
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) return null;
  // "+0.00" and "-0.00" must both become 0.
  return parsed === 0 ? 0 : parsed;
}

function toInteger(value: string): number | null {
  if (!INTEGER_PATTERN.test(value)) return null;
  const parsed = Number(value);
  return Number.isSafeInteger(parsed) ? parsed : null;
}

const TREATMENT_ALIASES: Record<string, string> = {
  BLANC: "WHITE",
};

/** Splits a cell on "|"/";" and on spaces when the whole text is not a known code. */
function parseTreatmentCodes(value: string, knownKeys: ReadonlySet<string>): string[] {
  const tokens: string[] = [];

  for (const piece of value
    .split(/[|;,]/)
    .map((part) => part.trim())
    .filter(Boolean)) {
    const wholeKey = treatmentKey(piece);
    if (knownKeys.has(wholeKey) || TREATMENT_ALIASES[wholeKey] || !/\s/.test(piece)) {
      tokens.push(piece.toUpperCase());
      continue;
    }

    const words = piece.split(/\s+/);
    let index = 0;
    while (index < words.length) {
      let matched = false;
      for (let size = Math.min(3, words.length - index); size >= 1; size -= 1) {
        const candidate = words.slice(index, index + size).join(" ");
        const key = treatmentKey(candidate);
        if (key && (knownKeys.has(key) || TREATMENT_ALIASES[key])) {
          tokens.push(candidate.toUpperCase());
          index += size;
          matched = true;
          break;
        }
      }
      if (!matched) {
        const word = words[index]!.toUpperCase();
        if (!IGNORED_TREATMENT_WORDS.has(treatmentKey(word))) tokens.push(word);
        index += 1;
      }
    }
  }

  return tokens;
}

export function validateLensRows(
  rows: LensCsvRow[],
  options: {
    validTreatmentCodes: readonly string[];
    /** Optional map of normalized alias key to database code (labels, aliases). */
    treatmentAliases?: Readonly<Record<string, string>>;
  },
): LensBatchValidation {
  const knownCodes = new Map(
    options.validTreatmentCodes.map((code) => [treatmentKey(code), code.toUpperCase()]),
  );
  const aliasMap = new Map<string, string>();
  for (const [alias, code] of Object.entries(options.treatmentAliases ?? {})) {
    aliasMap.set(treatmentKey(alias), code.toUpperCase());
  }
  for (const [alias, code] of Object.entries(TREATMENT_ALIASES)) {
    const key = treatmentKey(alias);
    if (!aliasMap.has(key)) aliasMap.set(key, code);
  }
  const knownKeys = new Set([...knownCodes.keys(), ...aliasMap.keys()]);
  const errors: LensRowIssue[] = [];
  const warnings: LensRowIssue[] = [];
  const validRows: LensBatchRow[] = [];

  for (const row of rows) {
    const { line, values } = row;
    const rowErrors: LensRowIssue[] = [];

    const addError = (column: LensCsvColumn, message: string) => {
      rowErrors.push({ line, column, message: `Ligne ${line} : ${message}` });
    };

    const isProgressive = values.type_of_lens === "PROGRESSIF";

    if (!values.type_of_lens) {
      addError("type_of_lens", "le type de verre est obligatoire.");
    } else if (!LENS_TYPES.includes(values.type_of_lens as LensCategory)) {
      addError(
        "type_of_lens",
        `le type « ${values.type_of_lens} » n'est pas reconnu (${LENS_TYPES.join(", ")}).`,
      );
    }

    const sideOfEye = values.side_of_eye as SideOfEye;
    if (!values.side_of_eye) {
      addError("side_of_eye", "le côté de l'œil est obligatoire.");
    } else if (!SIDE_OF_EYES.includes(sideOfEye)) {
      addError(
        "side_of_eye",
        `la valeur « ${values.side_of_eye} » n'est pas reconnue (UNIVERSAL, LEFT, RIGHT).`,
      );
    } else if (values.type_of_lens === "UNIFOCAUX" && sideOfEye !== "UNIVERSAL") {
      addError("side_of_eye", "un verre UNIFOCAUX doit avoir UNIVERSAL comme côté de l'œil.");
    } else if (isProgressive && sideOfEye === "UNIVERSAL") {
      addError("side_of_eye", "un verre PROGRESSIF doit avoir LEFT ou RIGHT comme côté de l'œil.");
    }

    const sphere = values.sph === "" ? null : toNumber(values.sph);
    if (values.sph === "") {
      addError("sph", "la sphère est obligatoire.");
    } else if (sphere === null || sphere < -40 || sphere > 40) {
      addError("sph", "la sphère doit être un nombre entre -40 et +40.");
    }

    let cylinder: number | null = null;
    if (values.cyl === "") {
      cylinder = null;
    } else {
      cylinder = toNumber(values.cyl);
      if (isProgressive) {
        addError("cyl", "le cylindre doit être vide pour un verre progressif.");
        cylinder = null;
      } else if (cylinder === null || cylinder < -20 || cylinder > 20) {
        addError("cyl", "le cylindre doit être un nombre entre -20 et +20.");
      }
    }

    let addition: number | null = null;
    if (isProgressive) {
      addition = values.add === "" ? null : toNumber(values.add);
      if (values.add === "") {
        addError("add", "une addition positive est obligatoire pour un verre progressif.");
      } else if (addition === null || addition <= 0) {
        addError("add", "l'addition doit être un nombre supérieur à zéro.");
      }
    } else if (values.add !== "") {
      addError("add", "l'addition doit être vide pour un verre non progressif.");
    }

    const quantity = toInteger(values.qte);
    if (values.qte === "") {
      addError("qte", "la quantité est obligatoire.");
    } else if (quantity === null || quantity < 0) {
      addError("qte", "la quantité doit être un nombre entier positif ou nul.");
    }

    const treatmentCodes: string[] = [];
    for (const code of parseTreatmentCodes(values.treatments, knownKeys)) {
      const key = treatmentKey(code);
      const aliasTarget = aliasMap.get(key);
      const canonicalCode =
        knownCodes.get(key) ??
        (aliasTarget ? knownCodes.get(treatmentKey(aliasTarget)) : undefined);

      if (!canonicalCode) {
        addError("treatments", `le traitement « ${code} » n'existe pas.`);
      } else if (!treatmentCodes.includes(canonicalCode)) {
        treatmentCodes.push(canonicalCode);
      }
    }

    if (rowErrors.length > 0) {
      errors.push(...rowErrors);
      continue;
    }

    validRows.push({
      line,
      lensType: values.type_of_lens === "UNIFOCAUX" ? "UNIFOCAL" : values.type_of_lens,
      sideOfEye,
      sphere: sphere as number,
      cylinder,
      addition,
      quantity: quantity as number,
      treatmentCodes,
    });
  }

  const groups = new Map<string, LensBatchRow[]>();
  for (const row of validRows) {
    const key = [
      row.lensType,
      row.sideOfEye,
      row.sphere,
      row.cylinder ?? "",
      row.addition ?? "",
      [...row.treatmentCodes].sort().join("|"),
    ].join(";");
    const bucket = groups.get(key) ?? [];
    bucket.push(row);
    groups.set(key, bucket);
  }

  for (const group of groups.values()) {
    if (group.length < 2) continue;
    const total = group.reduce((sum, row) => sum + row.quantity, 0);
    for (const row of group) {
      const otherLines = group
        .filter((candidate) => candidate.line !== row.line)
        .map((candidate) => candidate.line)
        .join(", ");
      warnings.push({
        line: row.line,
        column: "ligne",
        message: `Ligne ${row.line} : ce verre est aussi à la ligne ${otherLines} de ce fichier. Les quantités seront additionnées (${total} au total).`,
      });
    }
  }

  return { validRows, errors, warnings };
}

function csvCell(value: string): string {
  return `"${value.replace(/"/g, '""')}"`;
}

/** CSV report of errors and warnings, for the "Télécharger les erreurs" button. */
export function buildIssuesCsv(issues: LensRowIssue[]): string {
  const header = ["ligne", "colonne", "message"].join(",");
  const lines = issues.map((issue) =>
    [String(issue.line), COLUMN_LABELS[issue.column] ?? issue.column, issue.message]
      .map((cell) => csvCell(cell))
      .join(","),
  );
  return [header, ...lines].join("\r\n") + "\r\n";
}
