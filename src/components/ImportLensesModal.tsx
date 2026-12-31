import { useEffect, useMemo, useRef, useState } from "react";
import { AlertTriangle, Download, FileSpreadsheet, Upload, X } from "lucide-react";

import { fetchTreatments } from "@/services/products.services";
import type { LensBatchSummary } from "@/services/products.services";
import {
  LENS_CSV_TEMPLATE,
  MAX_IMPORT_FILE_BYTES,
  MAX_IMPORT_ROWS,
  buildIssuesCsv,
  buildTreatmentAliases,
  parseLensCsv,
  validateLensRows,
  type LensBatchRow,
  type LensCsvRow,
  type LensRowIssue,
} from "@/utils/lensBatch";
import LoadingSpinner from "./LoadingSpinner";

type ImportLensesModalProps = {
  isOpen: boolean;
  onClose: () => void;
  onSubmit: (rows: LensBatchRow[], fileName: string) => Promise<LensBatchSummary>;
};

function downloadCsv(fileName: string, content: string) {
  const blob = new Blob([`\uFEFF${content}`], { type: "text/csv;charset=utf-8;" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = fileName;
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
}

export default function ImportLensesModal({ isOpen, onClose, onSubmit }: ImportLensesModalProps) {
  const [treatmentCodes, setTreatmentCodes] = useState<string[]>([]);
  const [treatmentAliases, setTreatmentAliases] = useState<Record<string, string>>({});
  const [isLoadingTreatments, setIsLoadingTreatments] = useState(false);
  const [treatmentLoadError, setTreatmentLoadError] = useState("");

  const [fileName, setFileName] = useState("");
  const [parsedRows, setParsedRows] = useState<LensCsvRow[]>([]);
  const [parseErrors, setParseErrors] = useState<LensRowIssue[]>([]);
  const [fileError, setFileError] = useState("");

  const [isSubmitting, setIsSubmitting] = useState(false);
  const [result, setResult] = useState<LensBatchSummary | null>(null);

  const inputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (!isOpen) return;

    let cancelled = false;
    setIsLoadingTreatments(true);
    setTreatmentLoadError("");

    fetchTreatments(true)
      .then((treatments) => {
        if (cancelled) return;
        setTreatmentCodes(treatments.map(({ code }) => code.toUpperCase()));
        setTreatmentAliases(buildTreatmentAliases(treatments));
      })
      .catch((error: unknown) => {
        console.error("Erreur de chargement des traitements :", error);
        if (!cancelled) {
          setTreatmentLoadError("Impossible de charger les traitements. Veuillez réessayer.");
        }
      })
      .finally(() => {
        if (!cancelled) setIsLoadingTreatments(false);
      });

    return () => {
      cancelled = true;
    };
  }, [isOpen]);

  const validation = useMemo(() => {
    if (isLoadingTreatments || treatmentLoadError || parsedRows.length === 0) return null;
    return validateLensRows(parsedRows, {
      validTreatmentCodes: treatmentCodes,
      treatmentAliases,
    });
  }, [isLoadingTreatments, treatmentLoadError, parsedRows, treatmentCodes, treatmentAliases]);

  const rowErrors: LensRowIssue[] = validation?.errors ?? [];
  const rowWarnings: LensRowIssue[] = validation?.warnings ?? [];
  const allErrors = [...parseErrors, ...rowErrors];
  const validRowCount = validation?.validRows.length ?? 0;

  const errorsByLine = new Map<number, LensRowIssue[]>();
  for (const issue of rowErrors) {
    const bucket = errorsByLine.get(issue.line) ?? [];
    bucket.push(issue);
    errorsByLine.set(issue.line, bucket);
  }

  const warningsByLine = new Map<number, LensRowIssue[]>();
  for (const issue of rowWarnings) {
    const bucket = warningsByLine.get(issue.line) ?? [];
    bucket.push(issue);
    warningsByLine.set(issue.line, bucket);
  }

  const submitBlockReason = result
    ? "L'import est déjà terminé. Fermez la fenêtre pour continuer."
    : allErrors.length > 0
      ? "L'envoi est désactivé tant que le fichier contient des erreurs."
      : isLoadingTreatments
        ? "Chargement des traitements en cours."
        : treatmentLoadError
          ? "Les traitements ne sont pas disponibles."
          : validRowCount === 0
            ? "Sélectionnez un fichier CSV contenant au moins une ligne valide."
            : "";

  const resetState = () => {
    setFileName("");
    setParsedRows([]);
    setParseErrors([]);
    setFileError("");
    setResult(null);
    if (inputRef.current) inputRef.current.value = "";
  };

  if (!isOpen) return null;

  const handleClose = () => {
    if (isSubmitting) return;
    resetState();
    onClose();
  };

  const handleFile = async (file: File) => {
    setFileError("");
    setResult(null);
    setParsedRows([]);
    setParseErrors([]);
    setFileName(file.name);

    if (!/\.csv$/i.test(file.name)) {
      setFileError("Format non accepté. Sélectionnez un fichier au format .csv.");
      return;
    }

    if (file.size > MAX_IMPORT_FILE_BYTES) {
      setFileError("Le fichier dépasse 2 Mo. Découpez-le en plusieurs imports.");
      return;
    }

    const text = await file.text();
    const parsed = parseLensCsv(text);
    setParseErrors(parsed.errors);

    if (parsed.isBlocked) {
      setFileError(parsed.errors[0]?.message ?? "Le fichier n'a pas pu être lu.");
      return;
    }

    if (parsed.rows.length === 0) {
      setFileError("Le fichier ne contient aucune ligne de données.");
      return;
    }

    setParsedRows(parsed.rows);
  };

  const handleSubmit = async () => {
    if (!validation || validation.errors.length > 0 || isSubmitting) return;

    setIsSubmitting(true);
    setFileError("");
    setResult(null);

    try {
      const summary = await onSubmit(validation.validRows, fileName);
      setResult(summary);
    } catch (error) {
      console.error("Erreur lors de l'import des verres :", error);
      setFileError(
        error instanceof Error ? error.message : "Une erreur est survenue lors de l'import.",
      );
    } finally {
      setIsSubmitting(false);
    }
  };

  const renderLineIssues = (line: number) => {
    const errors = errorsByLine.get(line) ?? [];
    const warnings = warningsByLine.get(line) ?? [];
    if (errors.length === 0 && warnings.length === 0) {
      return <span className="text-xs font-medium text-emerald-700">Valide</span>;
    }

    return (
      <ul className="space-y-1 text-xs">
        {errors.map((issue) => (
          <li key={`error-${issue.message}`} className="text-red-700">
            {issue.message}
          </li>
        ))}
        {warnings.map((issue) => (
          <li key={`warning-${issue.message}`} className="text-amber-700">
            {issue.message}
          </li>
        ))}
      </ul>
    );
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) handleClose();
      }}
    >
      <div className="max-h-[90vh] w-full max-w-4xl overflow-y-auto rounded-2xl bg-white shadow-2xl">
        <div className="sticky top-0 z-10 flex items-center justify-between border-b border-gray-100 bg-white px-6 py-5">
          <div>
            <h2 className="text-xl font-semibold text-gray-900">Importer des verres</h2>
            <p className="mt-1 text-sm text-gray-500">
              Fichier CSV, {MAX_IMPORT_ROWS} lignes et 2 Mo maximum. Les quantités s'ajoutent au
              stock existant. Séparez plusieurs traitements par « | ».
            </p>
          </div>

          <button
            type="button"
            onClick={handleClose}
            disabled={isSubmitting}
            aria-label="Fermer"
            className="rounded-lg p-2 text-gray-500 transition hover:bg-gray-100 hover:text-gray-900 disabled:opacity-50"
          >
            <X size={20} />
          </button>
        </div>

        <div className="space-y-6 p-6">
          <section className="flex flex-wrap items-center gap-3">
            <button
              type="button"
              onClick={() => downloadCsv("modele-import-verres.csv", LENS_CSV_TEMPLATE)}
              className="inline-flex items-center gap-2 rounded-lg border border-gray-300 px-4 py-2.5 text-sm font-medium text-gray-700 transition hover:bg-gray-50"
            >
              <Download className="size-4" />
              Télécharger le modèle CSV
            </button>

            {allErrors.length > 0 && (
              <button
                type="button"
                onClick={() => downloadCsv("erreurs-import-verres.csv", buildIssuesCsv(allErrors))}
                className="inline-flex items-center gap-2 rounded-lg border border-red-200 bg-red-50 px-4 py-2.5 text-sm font-medium text-red-700 transition hover:bg-red-100"
              >
                <Download className="size-4" />
                Télécharger les erreurs
              </button>
            )}
          </section>

          <section>
            <div
              onDragOver={(e) => e.preventDefault()}
              onDrop={(e) => {
                e.preventDefault();
                const file = e.dataTransfer.files?.[0];
                if (file) void handleFile(file);
              }}
              className="rounded-xl border-2 border-dashed border-gray-300 bg-gray-50 p-8 text-center"
            >
              <div className="mx-auto mb-3 flex size-12 items-center justify-center rounded-full bg-white text-gray-500">
                <FileSpreadsheet className="size-6" />
              </div>
              <p className="text-sm font-medium text-gray-900">Déposez votre fichier CSV ici</p>
              <p className="mt-1 text-xs text-gray-500">
                ou choisissez un fichier avec le bouton ci-dessous.
              </p>

              <input
                ref={inputRef}
                id="lens-import-file"
                type="file"
                accept=".csv,text/csv"
                className="sr-only"
                onChange={(e) => {
                  const file = e.target.files?.[0];
                  if (file) void handleFile(file);
                }}
              />

              <label
                htmlFor="lens-import-file"
                className="mt-4 inline-flex cursor-pointer items-center gap-2 rounded-lg bg-primary px-4 py-2.5 text-sm font-medium text-white transition hover:bg-primary-hover"
              >
                <Upload className="size-4" />
                Choisir un fichier
              </label>

              {fileName && <p className="mt-3 text-xs text-gray-600">Fichier : {fileName}</p>}
            </div>

            {fileError && (
              <div
                role="alert"
                className="mt-3 rounded-lg border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700"
              >
                {fileError}
              </div>
            )}

            {parsedRows.length > 0 && parseErrors.length > 0 && (
              <ul className="mt-3 space-y-1 rounded-lg border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
                {parseErrors.map((issue) => (
                  <li key={issue.message}>{issue.message}</li>
                ))}
              </ul>
            )}

            {treatmentLoadError && (
              <div className="mt-3 rounded-lg border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
                {treatmentLoadError}
              </div>
            )}
          </section>

          {parsedRows.length > 0 && (
            <section className="space-y-3">
              <div className="flex flex-wrap items-center gap-2 text-xs font-medium">
                <span className="rounded-full bg-emerald-50 px-3 py-1 text-emerald-700">
                  {validRowCount} ligne(s) valide(s)
                </span>
                <span className="rounded-full bg-red-50 px-3 py-1 text-red-700">
                  {allErrors.length} erreur(s)
                </span>
                <span className="rounded-full bg-amber-50 px-3 py-1 text-amber-700">
                  {rowWarnings.length} avertissement(s)
                </span>
                <span className="rounded-full bg-gray-100 px-3 py-1 text-gray-600">
                  {parsedRows.length} ligne(s) lue(s)
                </span>
              </div>

              <div className="max-h-80 overflow-auto rounded-lg border border-gray-200">
                <table className="min-w-full divide-y divide-gray-200 text-left">
                  <thead className="sticky top-0 bg-gray-50">
                    <tr className="text-xs uppercase tracking-wide text-gray-500">
                      <th className="px-3 py-2 font-semibold">Ligne</th>
                      <th className="px-3 py-2 font-semibold">Type</th>
                      <th className="px-3 py-2 font-semibold">Œil</th>
                      <th className="px-3 py-2 font-semibold">Sphère</th>
                      <th className="px-3 py-2 font-semibold">Cylindre</th>
                      <th className="px-3 py-2 font-semibold">Addition</th>
                      <th className="px-3 py-2 font-semibold">Qté</th>
                      <th className="px-3 py-2 font-semibold">Traitements</th>
                      <th className="px-3 py-2 font-semibold">État</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-gray-100 bg-white">
                    {parsedRows.map((row) => {
                      const hasError = errorsByLine.has(row.line);
                      const hasWarning = warningsByLine.has(row.line);
                      const rowClass = hasError
                        ? "bg-red-50"
                        : hasWarning
                          ? "bg-amber-50"
                          : "bg-white";

                      return (
                        <tr key={row.line} className={rowClass}>
                          <td className="px-3 py-2 text-xs font-semibold text-gray-700">
                            {row.line}
                          </td>
                          <td className="px-3 py-2 text-xs text-gray-700">
                            {row.values.type_of_lens}
                          </td>
                          <td className="px-3 py-2 text-xs text-gray-700">
                            {row.values.side_of_eye}
                          </td>
                          <td className="px-3 py-2 text-xs text-gray-700">{row.values.sph}</td>
                          <td className="px-3 py-2 text-xs text-gray-700">{row.values.cyl}</td>
                          <td className="px-3 py-2 text-xs text-gray-700">{row.values.add}</td>
                          <td className="px-3 py-2 text-xs text-gray-700">{row.values.qte}</td>
                          <td className="px-3 py-2 text-xs text-gray-700">
                            {row.values.treatments || "—"}
                          </td>
                          <td className="min-w-56 px-3 py-2">{renderLineIssues(row.line)}</td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            </section>
          )}

          {result && (
            <section className="rounded-lg border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-800">
              <p className="font-semibold">Import terminé.</p>
              <p className="mt-1">
                {result.processedRows} ligne(s) traitée(s) : {result.createdProducts} produit(s)
                créé(s), {result.updatedProducts} produit(s) existant(s) incrémenté(s).
              </p>
            </section>
          )}

          {submitBlockReason && parsedRows.length > 0 && (
            <p className="flex items-start gap-2 text-sm text-gray-600">
              <AlertTriangle className="mt-0.5 size-4 shrink-0 text-amber-500" />
              {submitBlockReason}
            </p>
          )}

          <div className="flex justify-end gap-3 border-t border-gray-100 pt-5">
            <button
              type="button"
              onClick={handleClose}
              disabled={isSubmitting}
              className="rounded-lg px-4 py-2.5 text-sm font-medium text-gray-600 transition hover:bg-gray-100 disabled:opacity-50"
            >
              {result ? "Fermer" : "Annuler"}
            </button>

            <button
              type="button"
              onClick={() => void handleSubmit()}
              disabled={submitBlockReason !== "" || isSubmitting || validRowCount === 0}
              className="inline-flex items-center justify-center gap-2 rounded-lg bg-primary px-5 py-2.5 text-sm font-medium text-white transition hover:bg-primary-hover disabled:cursor-not-allowed disabled:opacity-50"
            >
              {isSubmitting ? <LoadingSpinner /> : `Importer ${validRowCount} ligne(s)`}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
