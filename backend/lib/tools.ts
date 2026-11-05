// Runs the tools Claude may call during chat. Every input is validated
// here; nothing reaches the database unchecked.

import type { SupabaseClient } from "@supabase/supabase-js";
import * as z from "zod/v4";
import type { FactRegistry } from "./citations.js";
import { processCandidate, type MemoryDeps } from "./memory/process.js";
import { validDate } from "./memory/rules.js";
import type { CandidateFact, MemoryOutcome } from "./memory/types.js";
import { knownPersonIds, type Person } from "./people.js";
import { retrieveFacts } from "./retrieve.js";

export interface TodoCard {
  type: "todo";
  id: string;
  list_id: string;
  list_name: string;
  title: string;
  due_date: string | null;
  remind_at: string | null;
  assignee_id: string | null;
  about_ids: string[];
}

export interface ToolContext {
  db: SupabaseClient;
  jwt: string;
  householdId: string;
  people: Person[];
  registry: FactRegistry;
  memory: MemoryDeps;
  // Lazily creates the chat's memory_source the first time a fact is remembered.
  chatSourceId: () => Promise<string | null>;
  onCard: (card: TodoCard) => void;
  onMemory: (outcome: MemoryOutcome) => void;
}

export interface ToolOutput {
  content: string;
  isError?: boolean;
}

const CreateTodoInput = z.object({
  title: z.string().trim().min(1).max(200),
  due_date: z.string().optional(),
  remind_at: z.string().optional(),
  assignee_id: z.string().optional(),
  about_ids: z.array(z.string()).optional(),
  list_name: z.string().max(80).optional(),
});

const RememberInput = z.object({
  statement: z.string().trim().min(1).max(500),
  person_ids: z.array(z.string()).optional(),
  topics: z.array(z.string()).optional(),
  fact_date: z.string().optional(),
  // Anything but "sensitive" counts as "none"; the privacy question still fires on is_personal.
  sensitivity: z.string().transform((s): "none" | "sensitive" => (s.trim().toLowerCase() === "sensitive" ? "sensitive" : "none")),
  is_personal: z.boolean(),
});

const SearchInput = z.object({
  query: z.string().trim().min(1).max(300),
  person_ids: z.array(z.string()).optional(),
});

export const DEFAULT_LIST = "Family";

// ISO time with an explicit offset (or Z), so the reminder isn't ambiguous.
export function validRemindAt(value: string | undefined): string | null {
  if (!value || !/(Z|[+-]\d{2}:\d{2})$/.test(value)) return null;
  const ms = Date.parse(value);
  return Number.isNaN(ms) ? null : new Date(ms).toISOString();
}

export async function runTool(ctx: ToolContext, name: string, input: unknown): Promise<ToolOutput> {
  switch (name) {
    case "create_todo":
      return createTodo(ctx, input);
    case "remember_fact":
      return rememberFact(ctx, input);
    case "search_memory":
      return searchMemory(ctx, input);
    default:
      return { content: `Unknown tool ${name}.`, isError: true };
  }
}

async function findOrCreateList(ctx: ToolContext, requested: string | undefined): Promise<{ id: string; name: string; fellBack: boolean }> {
  const wanted = requested?.trim() || DEFAULT_LIST;
  const { data: lists, error } = await ctx.db.from("todo_lists").select("id, name").eq("household_id", ctx.householdId);
  if (error) throw new Error("lists_load_failed");
  const byName = (n: string) => (lists ?? []).find((l) => (l.name as string).toLowerCase() === n.toLowerCase());

  const match = byName(wanted);
  if (match) return { id: match.id as string, name: match.name as string, fellBack: false };

  const family = byName(DEFAULT_LIST);
  if (family) return { id: family.id as string, name: family.name as string, fellBack: wanted !== DEFAULT_LIST };

  const { data: created, error: createError } = await ctx.db
    .from("todo_lists")
    .insert({ household_id: ctx.householdId, name: DEFAULT_LIST })
    .select("id, name")
    .single();
  if (createError || !created) throw new Error("list_create_failed");
  return { id: created.id as string, name: created.name as string, fellBack: wanted !== DEFAULT_LIST };
}

async function createTodo(ctx: ToolContext, raw: unknown): Promise<ToolOutput> {
  const parsed = CreateTodoInput.safeParse(raw);
  if (!parsed.success) return { content: "Invalid input: a title is required.", isError: true };
  const input = parsed.data;

  const dueDate = validDate(input.due_date);
  const remindAt = validRemindAt(input.remind_at);
  const assignee = input.assignee_id ? (knownPersonIds(ctx.people, [input.assignee_id])[0] ?? null) : null;
  const about = knownPersonIds(ctx.people, input.about_ids ?? []);
  const list = await findOrCreateList(ctx, input.list_name);

  const { data: todo, error } = await ctx.db
    .from("todos")
    .insert({
      list_id: list.id,
      household_id: ctx.householdId,
      title: input.title,
      due_date: dueDate,
      remind_at: remindAt,
      assignee_id: assignee,
      about_ids: about,
    })
    .select("id, title, due_date, remind_at, assignee_id, about_ids")
    .single();
  if (error || !todo) return { content: "Couldn't create the to-do.", isError: true };

  const card: TodoCard = {
    type: "todo",
    id: todo.id as string,
    list_id: list.id,
    list_name: list.name,
    title: todo.title as string,
    due_date: (todo.due_date as string | null) ?? null,
    remind_at: (todo.remind_at as string | null) ?? null,
    assignee_id: (todo.assignee_id as string | null) ?? null,
    about_ids: (todo.about_ids as string[]) ?? [],
  };
  ctx.onCard(card);

  const notes: string[] = [];
  if (list.fellBack) notes.push(`There is no list called "${input.list_name}", so it went on ${list.name}.`);
  if (input.due_date && !dueDate) notes.push("The due date wasn't a valid YYYY-MM-DD date and was left empty.");
  if (input.remind_at && !remindAt) notes.push("The reminder time had no UTC offset and was left empty.");
  return { content: JSON.stringify({ created: true, list: list.name, notes }) };
}

async function rememberFact(ctx: ToolContext, raw: unknown): Promise<ToolOutput> {
  const parsed = RememberInput.safeParse(raw);
  if (!parsed.success) return { content: "Invalid input: statement, sensitivity and is_personal are required.", isError: true };
  const input = parsed.data;

  const fact: CandidateFact = {
    statement: input.statement,
    person_ids: knownPersonIds(ctx.people, input.person_ids ?? []),
    topics: input.topics ?? [],
    fact_date: validDate(input.fact_date),
    valid_from: null,
    valid_until: null,
    is_lasting: true,
    is_speculative: false,
    sensitivity: input.sensitivity,
    personal_vs_family: input.is_personal ? "personal" : "family",
    confidence: "high",
  };

  const outcome = await processCandidate(ctx.memory, fact, { sourceId: await ctx.chatSourceId() });
  ctx.onMemory(outcome);

  if (outcome.memoryUpdates.length > 0) return { content: "Saved. The app shows 'Memory updated' with Undo." };
  const q = outcome.questions[0];
  if (q?.kind === "sensitive_confirm") {
    return { content: "Not saved yet: it looks personal, so the app is asking the parent how to save it. Mention that briefly." };
  }
  if (q?.kind === "conflict") {
    return { content: "Not saved yet: it conflicts with something already remembered. The app is asking which is right." };
  }
  const reason = outcome.skipped[0]?.reason;
  if (reason === "duplicate") return { content: "Already remembered; nothing new saved." };
  return { content: "Not saved." };
}

async function searchMemory(ctx: ToolContext, raw: unknown): Promise<ToolOutput> {
  const parsed = SearchInput.safeParse(raw);
  if (!parsed.success) return { content: "Invalid input: query is required.", isError: true };
  const facts = await retrieveFacts(
    { db: ctx.db, jwt: ctx.jwt, people: ctx.people },
    parsed.data.query,
    knownPersonIds(ctx.people, parsed.data.person_ids ?? []),
    8,
  );
  return { content: ctx.registry.render(facts) };
}
