/**
 * 送出後鎖住表單的送出按鈕，避免重複送出（watchlist-news-digest.md P4「立即產生」）。
 *
 * 掛在 form 上：data-behavior="submit-once"，可選 data-submitting-text 指定送出中顯示的文字。
 * 產生快報要跑 sidecar（約 20 秒），期間按鈕 disabled 並顯示進度文字；頁面整頁送出，回應後自然恢復。
 */
export function init(root: HTMLElement): void {
  if (!(root instanceof HTMLFormElement)) return;

  root.addEventListener("submit", () => {
    root
      .querySelectorAll<HTMLButtonElement>('button[type="submit"]')
      .forEach((btn) => {
        btn.disabled = true;
        btn.textContent = root.dataset.submittingText ?? "處理中…";
      });
  });
}
