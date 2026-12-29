// Only the widget owns the deadline. Rust enforces the persisted preference,
// single-flight, cooldown and backoff even for already queued IPC calls.
export class RefreshTimer {
  private due: number | null = null;
  private timer?: ReturnType<typeof setTimeout>;
  private polling = false;
  private resume = false;

  constructor(
    private enabled: boolean,
    private poll: (manual: boolean) => Promise<number | null>,
  ) {}

  setEnabled(enabled: boolean) {
    if (this.enabled === enabled) return;
    this.enabled = enabled;
    clearTimeout(this.timer);
    this.due = null;
    this.resume = enabled && this.polling;
    if (enabled && !this.polling) void this.request();
  }

  wake() {
    if (this.due !== null && Date.now() >= this.due * 1000) void this.request();
  }

  async request(manual = false) {
    if (this.polling || (!manual && !this.enabled)) return;
    this.polling = true;
    clearTimeout(this.timer);
    this.due = null;
    try {
      const next = await this.poll(manual);
      if (this.enabled && next !== null && !this.resume) {
        this.due = next;
        this.timer = setTimeout(
          () => void this.request(),
          Math.max(100, next * 1000 - Date.now()),
        );
      }
    } finally {
      this.polling = false;
      if (this.resume) {
        this.resume = false;
        void this.request();
      }
    }
  }
}
