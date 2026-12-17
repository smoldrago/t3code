import type { ElicitationRequest } from "@anthropic-ai/claude-agent-sdk";
import { assert, describe, it } from "@effect/vitest";

import { claudeCheckboxForm } from "./claudeCheckboxForm.ts";

const form = (properties: Record<string, unknown>, required?: string[]): ElicitationRequest => ({
  serverName: "files",
  message: "Delete «Permanent plan» (ID 7) for good?\nfolder notes",
  mode: "form",
  requestedSchema: { type: "object", properties, ...(required ? { required } : {}) },
});
const box = {
  type: "boolean",
  default: false,
  title: "완전히 삭제",
  description: "Tick to delete «Permanent plan» (ID 7).",
};

describe("claudeCheckboxForm", () => {
  it("shows the message and one box that ticking alone does not submit", () => {
    assert.deepEqual(claudeCheckboxForm(form({ delete: box }))?.questions, [
      {
        id: "delete",
        header: "완전히 삭제",
        question: "Delete «Permanent plan» (ID 7) for good?\nfolder notes",
        options: [
          {
            label: "완전히 삭제",
            description: "Tick to delete «Permanent plan» (ID 7).",
            value: "true",
          },
        ],
        multiSelect: true,
        allowCustomAnswer: false,
      },
    ]);
  });

  it("sends true only for a ticked box, and cancels without a submitted answer", () => {
    for (const request of [form({ delete: box }), form({ delete: box }, ["delete"])]) {
      const respond = claudeCheckboxForm(request)?.respond;
      assert.deepEqual(respond?.({ delete: ["true"] }), {
        action: "accept",
        content: { delete: true },
      });
      for (const unticked of [[], ["yes"]]) {
        assert.deepEqual(respond?.({ delete: unticked }), {
          action: "accept",
          content: { delete: false },
        });
      }
      for (const answers of [{}, { delete: "true" }, { other: ["true"] }]) {
        assert.deepEqual(respond?.(answers), { action: "cancel" });
      }
    }
  });

  it("leaves approval, remember and value forms to the approval card", () => {
    for (const properties of [
      {},
      { always_allow: { type: "boolean" } },
      { grant: { type: "boolean", title: "Remember for this session" } },
      { reason: { type: "string" } },
      { delete: box, reason: { type: "string" } },
    ]) {
      assert.isUndefined(claudeCheckboxForm(form(properties)));
    }
  });
});
