(() => {
  const dialog = document.querySelector("#qq-dialog");
  const number = dialog.querySelector("#qq-number");
  const copy = dialog.querySelector("#qq-copy");
  const label = copy.querySelector("span");
  const prompt = label.textContent;
  let reset;

  document.querySelector(".discuss").addEventListener("click", event => {
    if (!dialog.showModal || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    label.textContent = prompt;
    dialog.showModal();
  });

  dialog.addEventListener("click", event => {
    if (event.target === dialog) dialog.close();
  });

  copy.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(number.textContent);
      label.textContent = "已复制";
    } catch {
      window.getSelection().selectAllChildren(number);
      label.textContent = "请手动复制";
    }
    clearTimeout(reset);
    reset = setTimeout(() => { label.textContent = prompt; }, 2000);
  });
})();
