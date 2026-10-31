// Some clipboard sources decode UTF-8 bytes as Windows-1252. Recover only
// losslessly decodable runs containing multiple East Asian characters; ordinary
// accented text, ASCII, and already-correct Unicode are left alone.
const windows1252Extras = [
  0x20ac, 0x81, 0x201a, 0x192, 0x201e, 0x2026, 0x2020, 0x2021,
  0x2c6, 0x2030, 0x160, 0x2039, 0x152, 0x8d, 0x17d, 0x8f,
  0x90, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014,
  0x2dc, 0x2122, 0x161, 0x203a, 0x153, 0x9d, 0x17e, 0x178,
];
const byteByScalar = new Map(windows1252Extras.map((scalar, index) => [scalar, index + 0x80]));
const strictUtf8 = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true });

export function recoverClipboardText(input: string): string {
  const output: string[] = [];
  let run = "";
  let bytes: number[] = [];
  const flush = () => {
    let recovered = run;
    try {
      const candidate = strictUtf8.decode(Uint8Array.from(bytes));
      const eastAsian = candidate.match(/[\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef\u{20000}-\u{3134f}]/gu);
      if (candidate !== run && !candidate.includes("\ufffd") && (eastAsian?.length ?? 0) >= 2) recovered = candidate;
    } catch { /* A non-UTF-8 run may be genuine Western text. */ }
    output.push(recovered);
    run = "";
    bytes = [];
  };
  for (const character of input) {
    const scalar = character.codePointAt(0)!;
    const byte = byteByScalar.get(scalar) ?? (scalar <= 0xff ? scalar : undefined);
    if (byte === undefined) {
      flush();
      output.push(character);
    } else {
      run += character;
      bytes.push(byte);
    }
  }
  flush();
  return output.join("");
}
