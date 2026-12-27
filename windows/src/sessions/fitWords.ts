// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Cuts a sentence at a word to the lines it has (#658; SentenceFit in
// SessionSentence.swift). CSS cuts inside a word, and always at the end,
// where the question is: what was done gives way first.

export interface Words {
  /** Figures before the words, never cut: they go first when room is short. */
  facts?: string;
  said?: string;
  ask?: string;
}

/** Where a text may end: after each word, also in languages without spaces. */
export function wordEnds(text: string): number[] {
  const ends: number[] = [];
  if (typeof Intl.Segmenter === "function") {
    for (const { segment, index, isWordLike } of new Intl.Segmenter(undefined, { granularity: "word" }).segment(text))
      if (isWordLike) ends.push(index + segment.length);
  } else {
    for (const match of text.matchAll(/\S+/g)) ends.push(match.index + match[0].length);
  }
  // "auth.ts" is one word to the eye: past any marks comes a space, the end, or
  // a letter of a script that writes without spaces.
  return ends.filter((end) =>
    /^[\p{P}\p{S}]*(\s|$|[\p{sc=Han}\p{sc=Hiragana}\p{sc=Katakana}\p{sc=Thai}])/u.test(text.slice(end)),
  );
}

/** The longest start of `text`, cut after a word, for which `fits` holds; none when not even one word does. */
function longest(text: string, fits: (cut: string) => boolean): string | undefined {
  const ends = wordEnds(text);
  let low = 0;
  let high = ends.length - 1;
  while (low < high) {
    const middle = Math.floor((low + high) / 2);
    if (fits(`${text.slice(0, ends[middle])}…`)) low = middle + 1;
    else high = middle;
  }
  return low > 0 ? `${text.slice(0, ends[low - 1])}…` : undefined;
}

/** The words that fit: whole, else without the figures, else what was done cut, else the question cut. */
export function fitWords(words: Words, fits: (words: Words) => boolean): Words {
  if (fits(words)) return words;
  const { said, ask } = words;
  const bare: Words = { said, ask };
  if (words.facts && ask && fits(bare)) return bare;
  const facts = ask ? undefined : words.facts;
  const cutSaid = said ? longest(said, (cut) => fits({ facts, said: cut, ask })) : undefined;
  // Figures that would leave less than half of the sentence go before it does.
  if (cutSaid && !(facts && said && cutSaid.length * 2 < said.length)) return { facts, said: cutSaid, ask };
  if (facts && said) {
    const alone = fits({ said }) ? said : longest(said, (cut) => fits({ said: cut }));
    if (alone) return { said: alone };
  }
  if (!ask) return bare;
  if (fits({ ask })) return { ask };
  return { ask: longest(ask, (cut) => fits({ ask: cut })) ?? ask };
}
