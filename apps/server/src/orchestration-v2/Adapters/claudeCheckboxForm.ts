import type { ElicitationRequest, ElicitationResult } from "@anthropic-ai/claude-agent-sdk";
import type {
  OrchestrationV2UserInputQuestion,
  ProviderUserInputAnswers,
} from "@t3tools/contracts";

/** Marks a form's native request id. Only a person may submit one, so agents cannot tick a box. */
export const CHECKBOX_FORM_REQUEST_PREFIX = "mcp-checkbox-form:";

export interface ClaudeCheckboxForm {
  readonly questions: ReadonlyArray<OrchestrationV2UserInputQuestion>;
  readonly respond: (answers: ProviderUserInputAnswers) => ElicitationResult;
}

// "Remember this" boxes belong to the approval card, whose session option answers them.
const REMEMBER_BOX = /session|always|permanent|forever|persist/i;
const TICKED = "true";

const trimmed = (value: unknown) => (typeof value === "string" ? value.trim() : "");

/**
 * An MCP form made only of check boxes, as questions. The approval card has no box, so approving
 * there answers nothing. Each box is a multi-select with one option: a single choice submits on
 * the first click, and ticking must stay separate from submitting.
 */
export function claudeCheckboxForm(request: ElicitationRequest): ClaudeCheckboxForm | undefined {
  const properties = request.requestedSchema?.properties;
  if (request.mode === "url" || typeof properties !== "object" || properties === null) {
    return undefined;
  }
  const questions: OrchestrationV2UserInputQuestion[] = [];
  for (const [id, field] of Object.entries(properties as Record<string, unknown>)) {
    if (typeof field !== "object" || field === null || Reflect.get(field, "type") !== "boolean") {
      return undefined;
    }
    const label = trimmed(Reflect.get(field, "title")) || id;
    if (id === "" || id !== id.trim() || REMEMBER_BOX.test(id) || REMEMBER_BOX.test(label)) {
      return undefined;
    }
    questions.push({
      id,
      header: label,
      question: trimmed(request.message) || label,
      options: [
        {
          label,
          description: trimmed(Reflect.get(field, "description")) || label,
          value: TICKED,
        },
      ],
      multiSelect: true,
      allowCustomAnswer: false,
    });
  }
  if (questions.length === 0) return undefined;
  return {
    questions,
    respond: (answers) => {
      const content: Record<string, boolean> = {};
      for (const { id } of questions) {
        const answer = Object.hasOwn(answers, id) ? answers[id] : undefined;
        // No answer is not an unticked box: the person never submitted the form.
        if (!Array.isArray(answer)) return { action: "cancel" };
        content[id] = answer.includes(TICKED);
      }
      return { action: "accept", content };
    },
  };
}
