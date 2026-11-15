import { describe, expect, it } from "vitest";
import { init } from "./submitOnce";

function buildForm(submittingText?: string): HTMLFormElement {
  const form = document.createElement("form");
  if (submittingText) form.dataset.submittingText = submittingText;
  const btn = document.createElement("button");
  btn.type = "submit";
  btn.textContent = "立即產生";
  form.appendChild(btn);
  form.addEventListener("submit", (e) => e.preventDefault());
  document.body.appendChild(form);
  return form;
}

function button(form: HTMLFormElement): HTMLButtonElement {
  const btn = form.querySelector("button");
  if (!(btn instanceof HTMLButtonElement)) throw new Error("no button");
  return btn;
}

describe("submitOnce", () => {
  it("送出後按鈕 disabled 並顯示 data-submitting-text", () => {
    const form = buildForm("產生中…");
    init(form);
    form.dispatchEvent(new Event("submit", { cancelable: true }));

    expect(button(form).disabled).toBe(true);
    expect(button(form).textContent).toBe("產生中…");
  });

  it("沒有 data-submitting-text 時顯示預設文字", () => {
    const form = buildForm();
    init(form);
    form.dispatchEvent(new Event("submit", { cancelable: true }));

    expect(button(form).textContent).toBe("處理中…");
  });

  it("掛在非 form 元素上不做事", () => {
    const div = document.createElement("div");
    expect(() => init(div)).not.toThrow();
  });
});
