// Stamping a released e-copy: a QR code and a check code in the
// bottom-right corner of every page, which open the original kept in
// SmartSchool (see the verify-document function and the app's Verify a
// document page). Kept apart from index.ts so it can be tried on its own.

import { PDFDocument, PDFFont, PDFPage, rgb, StandardFonts } from "npm:pdf-lib@1.17.1";
import QRCode from "npm:qrcode@1.5.4";

export const SITE_HOST = "medinasmartschool.com";

/** What the QR code opens. The web app uses # links. */
export const verifyUrl = (code: string) =>
  `https://${SITE_HOST}/#/verify/${code}`;

/** Letters and digits that can't be mistaken for one another. */
const ALPHABET = "23456789ABCDEFGHJKMNPQRSTWXYZ"; // 29 symbols

/** A random 10-symbol check code (about 48 bits: too many to guess). */
export function newCode(): string {
  const out: string[] = [];
  const b = new Uint8Array(16);
  while (out.length < 10) {
    crypto.getRandomValues(b);
    for (const v of b) {
      // 232 = 29 * 8: values above it are skipped so every symbol is
      // equally likely.
      if (v < 232 && out.length < 10) out.push(ALPHABET[v % 29]);
    }
  }
  return out.join("");
}

export const displayCode = (code: string) =>
  `${code.slice(0, 5)}-${code.slice(5)}`;

export type Kind = "pdf" | "jpg" | "png";

/** The file's type from its first bytes, or null for anything else. */
export function sniff(bytes: Uint8Array): Kind | null {
  const at = (i: number) => bytes[i];
  if (at(0) === 0x25 && at(1) === 0x50 && at(2) === 0x44 && at(3) === 0x46) {
    return "pdf"; // %PDF
  }
  if (at(0) === 0xff && at(1) === 0xd8 && at(2) === 0xff) return "jpg";
  if (at(0) === 0x89 && at(1) === 0x50 && at(2) === 0x4e && at(3) === 0x47) {
    return "png";
  }
  return null;
}

/** A problem with the uploaded file, worded for the Registrar. */
export class StampError extends Error {}

// A4 in points (1 cm = 28.35 pt).
const A4: [number, number] = [595.28, 841.89];

/**
 * [bytes] as a PDF with the check box on every page. A photo becomes a
 * one-page A4 PDF first, with room left at the bottom for the box.
 */
export async function toStampedPdf(
  bytes: Uint8Array,
  kind: Kind,
  code: string,
): Promise<Uint8Array> {
  let doc: PDFDocument;
  if (kind === "pdf") {
    try {
      doc = await PDFDocument.load(bytes);
      // A damaged file can load and only fail once its pages are read.
      doc.getPages();
    } catch (e) {
      const encrypted = String((e as Error)?.message ?? e)
        .toLowerCase()
        .includes("encrypt");
      throw new StampError(
        encrypted
          ? "This PDF has a password. Save it again without a password, then upload it."
          : "This PDF couldn't be read. Save it again as a PDF, then upload it.",
      );
    }
  } else {
    doc = await PDFDocument.create();
    const image = kind === "jpg"
      ? await doc.embedJpg(bytes)
      : await doc.embedPng(bytes);
    const page = doc.addPage(A4);
    const margin = 28;
    const bottom = 120; // room for the check box
    const boxW = A4[0] - 2 * margin;
    const boxH = A4[1] - margin - bottom;
    const s = Math.min(boxW / image.width, boxH / image.height);
    const w = image.width * s;
    const h = image.height * s;
    page.drawImage(image, {
      x: (A4[0] - w) / 2,
      y: A4[1] - margin - h,
      width: w,
      height: h,
    });
  }

  if (doc.getPageCount() === 0) {
    throw new StampError("This PDF has no pages.");
  }

  const qr = QRCode.create(verifyUrl(code), { errorCorrectionLevel: "M" });
  const font = await doc.embedFont(StandardFonts.Helvetica);
  const bold = await doc.embedFont(StandardFonts.HelveticaBold);
  for (const page of doc.getPages()) {
    stampPage(page, qr.modules, code, font, bold);
  }
  return await doc.save();
}

type Modules = { size: number; data: Uint8Array | boolean[] };

// The box: "SCAN TO VERIFY", the QR code (2 cm), the code and the site,
// about 3.6 x 3.3 cm in the bottom-right corner. (Pages are assumed
// upright; a page saved with a /Rotate flag gets it in another corner.)
function stampPage(
  page: PDFPage,
  modules: Modules,
  code: string,
  font: PDFFont,
  bold: PDFFont,
) {
  const crop = page.getCropBox();
  const green = rgb(0, 0.4, 0.2);
  const dark = rgb(0, 0, 0);
  const grey = rgb(0.35, 0.35, 0.35);

  const qrSize = 56;
  const pad = 5;
  const edge = 14; // distance from the page edges

  const label = "SCAN TO VERIFY";
  const codeLine = `Code: ${displayCode(code)}`;
  const siteLine = `Verify at ${SITE_HOST}`;
  const labelSize = 6;
  const codeSize = 7.5;
  const siteSize = 5.5;

  const innerW = Math.max(
    qrSize,
    bold.widthOfTextAtSize(label, labelSize),
    bold.widthOfTextAtSize(codeLine, codeSize),
    font.widthOfTextAtSize(siteLine, siteSize),
  );
  const boxW = innerW + 2 * pad;
  const boxH = pad + labelSize + 3 + qrSize + 4 + codeSize + 2 + siteSize + pad;
  const x0 = crop.x + crop.width - edge - boxW;
  const y0 = crop.y + edge;

  page.drawRectangle({
    x: x0,
    y: y0,
    width: boxW,
    height: boxH,
    color: rgb(1, 1, 1),
    borderColor: rgb(0.75, 0.75, 0.75),
    borderWidth: 0.5,
  });

  const centre = (text: string, f: PDFFont, size: number, y: number, color = dark) =>
    page.drawText(text, {
      x: x0 + (boxW - f.widthOfTextAtSize(text, size)) / 2,
      y,
      size,
      font: f,
      color,
    });

  let y = y0 + boxH - pad - labelSize;
  centre(label, bold, labelSize, y, green);

  // The QR code, as vector squares so it prints sharp. Dark runs in a row
  // are drawn as one rectangle.
  const n = modules.size;
  const cell = qrSize / n;
  const qrX = x0 + (boxW - qrSize) / 2;
  const qrTop = y - 3;
  for (let r = 0; r < n; r++) {
    let c = 0;
    while (c < n) {
      if (!modules.data[r * n + c]) {
        c++;
        continue;
      }
      const start = c;
      while (c < n && modules.data[r * n + c]) c++;
      page.drawRectangle({
        x: qrX + start * cell,
        y: qrTop - (r + 1) * cell,
        width: (c - start) * cell + 0.01, // no hairline gaps between runs
        height: cell + 0.01,
        color: dark,
      });
    }
  }

  y = qrTop - qrSize - 4 - codeSize;
  centre(codeLine, bold, codeSize, y);
  y -= 2 + siteSize;
  centre(siteLine, font, siteSize, y, grey);
}
