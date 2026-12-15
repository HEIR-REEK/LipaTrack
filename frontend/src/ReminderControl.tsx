import { useState } from "react";
import { BellRing } from "lucide-react";
import { apiRequest } from "./api";
import "./integrations.css";

export type ReminderStatus = { sms: boolean; whatsapp: boolean };
type Kind = "OVERDUE_DEBT" | "OVERDUE_BORROWING";
type Channel = "SMS" | "WHATSAPP";

export function ReminderControl({
  kind,
  entityId,
  status,
}: {
  kind: Kind;
  entityId: string;
  status?: ReminderStatus;
}) {
  const [channel, setChannel] = useState<Channel>(
    status?.sms ? "SMS" : "WHATSAPP",
  );
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");

  if (!status || (!status.sms && !status.whatsapp)) return null;

  async function send() {
    setBusy(true);
    setError("");
    setMessage("");
    try {
      const res = await apiRequest("reminders/send", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ kind, entity_id: entityId, channel }),
      });
      if (!res.ok) {
        setError(res.data?.detail || "Could not send the reminder.");
        return;
      }
      if (res.data?.status === "SENT") {
        setMessage(
          `Reminder sent via ${channel === "SMS" ? "SMS" : "WhatsApp"}.`,
        );
        setOpen(false);
      } else if (res.data?.status === "SKIPPED_UNCONFIGURED") {
        setMessage(
          "Attempt recorded, but no provider is configured; nothing was sent.",
        );
        setOpen(false);
      } else {
        setError(
          `Provider could not deliver the message${
            res.data?.error ? `: ${res.data.error}` : "."
          }`,
        );
      }
    } catch {
      setError("Network unavailable. The reminder was not sent.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="integration-panel">
      <div className="integration-head">
        <strong>
          <BellRing size={16} /> Send reminder
        </strong>
        {open && (
          <select
            aria-label="Reminder channel"
            value={channel}
            onChange={(e) => setChannel(e.target.value as Channel)}
          >
            {status.sms && <option value="SMS">SMS</option>}
            {status.whatsapp && <option value="WHATSAPP">WhatsApp</option>}
          </select>
        )}
      </div>
      {message && (
        <p role="status" className="text-emerald-800">
          {message}
        </p>
      )}
      {error && (
        <p role="alert" className="text-red-700">
          {error}
        </p>
      )}
      {open ? (
        <>
          <p>
            This sends a real {channel === "SMS" ? "SMS" : "WhatsApp"} message
            to the customer's saved phone number and may incur provider charges.
            LipaTrack writes the message from the current balance or due date.
          </p>
          <div className="actions">
            <button className="green" disabled={busy} onClick={send}>
              {busy
                ? "Sending…"
                : `Send ${channel === "SMS" ? "SMS" : "WhatsApp"}`}
            </button>
            <button type="button" onClick={() => setOpen(false)}>
              Cancel
            </button>
          </div>
        </>
      ) : (
        <button
          className="mt-2"
          onClick={() => {
            setOpen(true);
            setMessage("");
            setError("");
          }}
        >
          Send reminder
        </button>
      )}
    </div>
  );
}
