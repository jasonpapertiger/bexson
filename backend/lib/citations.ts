// Short fact ids ([F1], [F2], ...), untrusted-source wrapping, and mapping
// the ids Claude cites back to citation objects. Pure, no I/O.

export interface RetrievedFact {
  fact_id: string;
  statement: string;
  source_id: string | null;
  source_kind: string | null; // memory_sources.kind, when known
  added_by_name: string | null;
  created_at: string; // ISO timestamp
  fact_date: string | null; // YYYY-MM-DD
}

export interface Citation {
  n: number; // 1-based footnote number, in order of first appearance in the answer
  id: string; // "F12" — appears verbatim in the answer text as "[F12]"
  fact_id: string;
  source_id: string | null;
  label: string; // e.g. "Note by Jason"
  date: string; // YYYY-MM-DD
}

// Escapes angle brackets so stored text can't close the wrapper tag or
// fake another one.
export function escapeForTag(text: string): string {
  return text.replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

export function untrustedBlock(id: string, body: string, attrs: Record<string, string> = {}): string {
  const extra = Object.entries(attrs)
    .map(([k, v]) => ` ${k}="${escapeForTag(v).replace(/"/g, "&quot;")}"`)
    .join("");
  return `<untrusted_source id="${id}"${extra}>\n${escapeForTag(body)}\n</untrusted_source>`;
}

const SOURCE_LABELS: Record<string, string> = {
  chat: "Chat",
  typed: "Note",
  dictated: "Voice note",
  photo: "Photo",
  pdf: "PDF",
  link: "Link",
  share_text: "Shared text",
  calendar: "Calendar",
};

export function citationLabel(fact: Pick<RetrievedFact, "source_kind" | "added_by_name">): string {
  const kind = (fact.source_kind && SOURCE_LABELS[fact.source_kind]) || "Note";
  return fact.added_by_name ? `${kind} by ${fact.added_by_name}` : kind;
}

export function citationDate(fact: Pick<RetrievedFact, "fact_date" | "created_at">): string {
  return fact.fact_date ?? fact.created_at.slice(0, 10);
}

// Gives each retrieved fact a short id for this request. The same fact
// always gets the same id, and numbering continues across tool calls.
export class FactRegistry {
  private byId = new Map<string, RetrievedFact>();
  private byFactId = new Map<string, string>();

  register(fact: RetrievedFact): string {
    const existing = this.byFactId.get(fact.fact_id);
    if (existing) return existing;
    const id = `F${this.byId.size + 1}`;
    this.byId.set(id, fact);
    this.byFactId.set(fact.fact_id, id);
    return id;
  }

  get(id: string): RetrievedFact | undefined {
    return this.byId.get(id);
  }

  // Renders facts as untrusted blocks for the prompt.
  render(facts: RetrievedFact[]): string {
    if (facts.length === 0) return "<retrieved_facts>\n(none found)\n</retrieved_facts>";
    const blocks = facts.map((f) => {
      const id = this.register(f);
      return untrustedBlock(id, f.statement, { label: citationLabel(f), date: citationDate(f) });
    });
    return `<retrieved_facts>\n${blocks.join("\n")}\n</retrieved_facts>`;
  }
}

// All fact ids cited in the text, in order of first appearance. Accepts
// "[F3]" and "[F3, F7]".
export function extractCitationIds(text: string): string[] {
  const seen: string[] = [];
  const re = /\[(F\d+(?:\s*,\s*F\d+)*)\]/g;
  for (const match of text.matchAll(re)) {
    for (const id of (match[1] ?? "").split(",").map((s) => s.trim())) {
      if (!seen.includes(id)) seen.push(id);
    }
  }
  return seen;
}

// Feed it the growing answer text; it returns citations not yet emitted.
// Unknown ids (the model made one up) are ignored.
export class CitationTracker {
  private emitted = new Map<string, Citation>();

  constructor(private registry: FactRegistry) {}

  update(fullText: string): Citation[] {
    const fresh: Citation[] = [];
    for (const id of extractCitationIds(fullText)) {
      if (this.emitted.has(id)) continue;
      const fact = this.registry.get(id);
      if (!fact) continue;
      const citation: Citation = {
        n: this.emitted.size + 1,
        id,
        fact_id: fact.fact_id,
        source_id: fact.source_id,
        label: citationLabel(fact),
        date: citationDate(fact),
      };
      this.emitted.set(id, citation);
      fresh.push(citation);
    }
    return fresh;
  }

  all(): Citation[] {
    return [...this.emitted.values()];
  }
}
