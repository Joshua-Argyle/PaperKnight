const actions = {
  ArrowLeft: "left", ArrowRight: "right", a: "previous", d: "next",
  " ": "attack1", Enter: "attack2", q: "tactical", e: "offensive", p: "both",
  Tab: "cycle"
};

const BattleKeys = {
  mounted() {
    this.onKey = event => {
      if (event.defaultPrevented || event.ctrlKey || event.metaKey || event.altKey || event.shiftKey) return;
      if (event.target.closest("input, textarea, select, [contenteditable]")) return;
      if (event.target.closest("button, a") && [" ", "Enter", "Tab"].includes(event.key)) return;
      if (event.key === "Tab" && this.el.dataset.cycle !== "true") return;

      const key = event.key.length === 1 ? event.key.toLowerCase() : event.key;
      const action = actions[key];
      if (!action || this.el.querySelector(".result")) return;

      event.preventDefault();
      const button = this.el.querySelector(`button[phx-value-action="${action}"]`);
      if (!event.repeat && button && !button.disabled) this.pushEvent("command", {action});
    };

    window.addEventListener("keydown", this.onKey);
  },

  destroyed() {
    window.removeEventListener("keydown", this.onKey);
  }
};

const CopyRoom = {
  mounted() {
    this.el.addEventListener("click", async () => {
      const code = document.getElementById("room-code");
      code.select();
      try {
        await navigator.clipboard.writeText(code.value);
        this.el.textContent = "Copied";
      } catch {
        code.focus();
        code.select();
      }
    });
  }
};

const liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {
  params: {_csrf_token: document.querySelector('meta[name="csrf-token"]').content},
  hooks: {BattleKeys, CopyRoom}
});
liveSocket.connect();
