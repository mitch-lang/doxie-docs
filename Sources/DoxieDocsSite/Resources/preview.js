// 'dxd serve' adds this to each page. It loads the page again after a change, and shows why a build failed.
(() => {
  const { build } = document.currentScript.dataset;
  let box;

  const show = (problem) => {
    if (!problem) return box?.remove();
    box ??= document.createElement("pre");
    box.setAttribute("role", "alert");
    box.style.cssText = `position: fixed; inset: auto 0 0; z-index: 9999; max-height: 60vh; margin: 0; padding: 1rem 1.5rem; overflow: auto;
      border: 0; border-top: 4px solid #e5484d; border-radius: 0; background: #1c1c1f; color: #f5f5f5; font: 13px/1.5 ui-monospace, monospace; white-space: pre-wrap`;
    if (box.isConnected && box.textContent === problem) return;
    box.textContent = problem;
    document.body.append(box);
    box.scrollTop = box.scrollHeight; // What went wrong is at the end.
  };

  const check = async () => {
    try {
      // Not just the path, because a page can have another base address.
      const status = await (await fetch(location.origin + "/.dxd/status")).json();
      if (status.build !== build) return location.reload();
      show(status.problem);
    } catch {} // 'dxd serve' has stopped, and may start again.
    setTimeout(check, 500);
  };
  check();
})();
