"""EcoBot Gradio frontend.

A thin client over the EcoBot FastAPI backend (see docs/API.md). Covers all
input modalities: text/chat, image (2-step confirm), voice (2-step confirm),
batch, and facility lookup.

Run locally:
    BACKEND_URL=http://localhost:8000/api/v1 python app.py

Deploy on Hugging Face Spaces:
    Set the `BACKEND_URL` Space secret to your deployed backend's /api/v1 URL.
"""

from __future__ import annotations

import os
from typing import Any

import gradio as gr
import requests

# --- Configuration ----------------------------------------------------------
BACKEND_URL = os.environ.get("BACKEND_URL", "http://localhost:8000/api/v1").rstrip("/")
REQUEST_TIMEOUT = int(os.environ.get("REQUEST_TIMEOUT", "120"))

BIN_EMOJI = {
    "green": "🟢",
    "blue": "🔵",
    "red": "🔴",
    "black": "⚫",
    "grey": "⚪",
}
CONFIDENCE_EMOJI = {"high": "✅", "medium": "🟡", "low": "⚠️"}


# --- HTTP helpers -----------------------------------------------------------
def _post_json(path: str, payload: dict[str, Any]) -> dict[str, Any]:
    """POST a JSON body and return the parsed response (raises on non-2xx)."""
    resp = requests.post(f"{BACKEND_URL}{path}", json=payload, timeout=REQUEST_TIMEOUT)
    resp.raise_for_status()
    return resp.json()


def _post_file(path: str, file_path: str, data: dict[str, Any]) -> dict[str, Any]:
    """POST multipart/form-data with a single file field plus form fields."""
    with open(file_path, "rb") as fh:
        files = {"file": (os.path.basename(file_path), fh)}
        form = {k: v for k, v in data.items() if v not in (None, "")}
        resp = requests.post(
            f"{BACKEND_URL}{path}", files=files, data=form, timeout=REQUEST_TIMEOUT
        )
    resp.raise_for_status()
    return resp.json()


def _err(exc: Exception) -> str:
    """Render an exception as a user-facing markdown error string."""
    if isinstance(exc, requests.HTTPError) and exc.response is not None:
        try:
            detail = exc.response.json().get("detail", exc.response.text)
        except Exception:
            detail = exc.response.text
        return f"❌ **Error {exc.response.status_code}:** {detail}"
    if isinstance(exc, requests.ConnectionError):
        return f"❌ **Cannot reach backend** at `{BACKEND_URL}`. Is it running / is `BACKEND_URL` set?"
    return f"❌ **Error:** {exc}"


# --- Result formatting ------------------------------------------------------
def _format_result(data: dict[str, Any]) -> str:
    """Render a full classification response as a markdown card."""
    bin_color = data.get("bin_color", "grey")
    emoji = BIN_EMOJI.get(bin_color, "🗑️")
    conf = data.get("confidence", "")
    parts = [
        f"### {emoji} {data.get('bin_label', 'Unknown bin')}  —  *{data.get('item', '')}*",
        f"**Category:** `{data.get('category', '?')}`  |  "
        f"**Recyclable:** {'Yes' if data.get('recyclable') else 'No'}  |  "
        f"**Confidence:** {CONFIDENCE_EMOJI.get(conf, '')} {conf}",
    ]
    if data.get("reason"):
        parts.append(f"> {data['reason']}")
    steps = data.get("preparation_steps") or []
    if steps:
        parts.append("**Preparation:**\n" + "\n".join(f"- {s}" for s in steps))
    if data.get("safety_notes"):
        parts.append(f"⚠️ **Safety:** {data['safety_notes']}")
    if data.get("special_facility_required"):
        parts.append("🏭 **Requires a special disposal facility.**")
    if data.get("environmental_fact"):
        parts.append(f"🌱 *{data['environmental_fact']}*")
    facilities = data.get("nearby_facilities") or []
    if facilities:
        parts.append(_format_facilities(facilities))
    if data.get("natural_response"):
        parts.append(f"\n---\n{data['natural_response']}")
    return "\n\n".join(parts)


def _format_facilities(facilities: list[dict[str, Any]]) -> str:
    """Render a list of facilities as a markdown block."""
    lines = ["**Nearby facilities:**"]
    for f in facilities:
        verified = " ✔️" if f.get("verified") else ""
        cats = ", ".join(f.get("accepted_categories", []))
        lines.append(
            f"- **{f.get('name', '')}**{verified} — {f.get('address', '')}, "
            f"{f.get('city', '')} {f.get('pincode', '')}  \n"
            f"  🕑 {f.get('operating_hours', 'N/A')} · ☎️ {f.get('contact', 'N/A')} · "
            f"accepts: {cats}"
        )
    return "\n".join(lines)


# --- Tab handlers -----------------------------------------------------------
def chat_respond(
    message: str,
    history: list[dict[str, str]],
    session_id: str | None,
    location: str,
) -> tuple[list[dict[str, str]], str | None, str]:
    """Handle a chat turn. First turn classifies; later turns use /chat."""
    if not message.strip():
        return history, session_id, ""
    history = history + [{"role": "user", "content": message}]
    try:
        if session_id:
            data = _post_json(
                "/chat",
                {"message": message, "session_id": session_id, "location": location or None},
            )
            reply = data.get("reply", "")
            if data.get("classification"):
                reply += "\n\n" + _format_result(data["classification"])
        else:
            data = _post_json(
                "/classify/text",
                {"text": message, "location": location or None, "include_facilities": True},
            )
            session_id = data.get("session_id")
            reply = data.get("natural_response") or ""
            reply = (reply + "\n\n" + _format_result(data)).strip()
    except Exception as exc:  # noqa: BLE001 - surface any failure to the user
        reply = _err(exc)
    history = history + [{"role": "assistant", "content": reply}]
    return history, session_id, ""


def image_identify(file_path: str | None, session_id: str | None, location: str):
    """Step 1: upload image, get identification + confirmation prompt."""
    if not file_path:
        return "Please upload an image first.", None, gr.update(visible=False)
    try:
        data = _post_file(
            "/classify/image", file_path, {"session_id": session_id, "location": location}
        )
        prompt = data.get("confirmation_question") or f"Is this {data.get('identified_item')}?"
        return f"🔎 {prompt}", data.get("pending_id"), gr.update(visible=True)
    except Exception as exc:  # noqa: BLE001
        return _err(exc), None, gr.update(visible=False)


def _confirm(path: str, pending_id, correction, session_id, location):
    """Shared step-2 confirm logic for image and voice."""
    if not pending_id:
        return "Run step 1 first.", session_id
    try:
        confirmed = not (correction or "").strip()
        data = _post_json(
            path,
            {
                "pending_id": pending_id,
                "confirmed": confirmed,
                "corrected_item": None if confirmed else correction.strip(),
                "session_id": session_id,
                "location": location or None,
                "include_facilities": True,
            },
        )
        return _format_result(data), data.get("session_id", session_id)
    except Exception as exc:  # noqa: BLE001
        return _err(exc), session_id


def voice_identify(file_path: str | None, session_id: str | None, location: str):
    """Step 1: upload audio, get transcription + confirmation prompt."""
    if not file_path:
        return "Please record or upload audio first.", None, gr.update(visible=False)
    try:
        data = _post_file(
            "/classify/voice", file_path, {"session_id": session_id, "location": location}
        )
        prompt = data.get("confirmation_question") or f'I heard: "{data.get("transcription")}". Correct?'
        return f"🎤 {prompt}", data.get("pending_id"), gr.update(visible=True)
    except Exception as exc:  # noqa: BLE001
        return _err(exc), None, gr.update(visible=False)


def batch_classify(items_text: str, session_id: str | None, location: str):
    """Classify a newline-separated list of items."""
    items = [line.strip() for line in (items_text or "").splitlines() if line.strip()][:20]
    if not items:
        return [], "Enter at least one item (one per line)."
    try:
        data = _post_json(
            "/classify/batch",
            {"items": items, "session_id": session_id, "location": location or None},
        )
        rows = [
            [
                r.get("item"),
                f"{BIN_EMOJI.get(r.get('bin_color'), '')} {r.get('bin_label')}",
                r.get("category"),
                "Yes" if r.get("recyclable") else "No",
                "⚠️" if r.get("is_hazardous") else "",
            ]
            for r in data.get("items", [])
        ]
        summary = f"**{data.get('total', 0)} items** · ⚠️ {data.get('hazardous_count', 0)} hazardous"
        return rows, summary
    except Exception as exc:  # noqa: BLE001
        return [], _err(exc)


def facility_search(city: str, pincode: str, category: str):
    """Look up recycling/disposal facilities."""
    if not city and not pincode:
        return "Enter a city or pincode."
    try:
        data = _post_json(
            "/facilities",
            {
                "city": city or None,
                "pincode": pincode or None,
                "category": category or None,
                "limit": 5,
            },
        )
        facilities = data.get("facilities", [])
        if not facilities:
            return "No facilities found."
        return _format_facilities(facilities)
    except Exception as exc:  # noqa: BLE001
        return _err(exc)


CATEGORY_CHOICES = [
    "", "wet_waste", "dry_waste", "hazardous", "e_waste",
    "sanitary", "construction", "non_recyclable",
]


# --- UI ---------------------------------------------------------------------
def build_ui() -> gr.Blocks:
    with gr.Blocks(title="EcoBot — Waste Classifier", theme=gr.themes.Soft()) as demo:
        session_id = gr.State(None)
        gr.Markdown(
            "# ♻️ EcoBot — Waste Classification Assistant\n"
            "Classify any waste item for correct disposal in India. "
            "Text · Image · Voice · Batch."
        )
        location = gr.Textbox(
            label="📍 Location (optional)", placeholder="e.g. Bengaluru or 560105"
        )

        with gr.Tab("💬 Chat / Text"):
            chatbot = gr.Chatbot(type="messages", height=420, label="EcoBot")
            msg = gr.Textbox(
                placeholder="Ask about any item, e.g. 'is a pizza box recyclable?'",
                show_label=False,
            )
            msg.submit(chat_respond, [msg, chatbot, session_id, location], [chatbot, session_id, msg])

        with gr.Tab("📷 Image"):
            img = gr.Image(type="filepath", label="Upload a photo of the item")
            img_btn = gr.Button("Identify", variant="primary")
            img_prompt = gr.Markdown()
            pending_img = gr.State(None)
            with gr.Row(visible=False) as img_confirm_row:
                img_correction = gr.Textbox(
                    label="Correction (leave empty if the identification is correct)",
                    placeholder="e.g. it's actually a glass jar",
                    scale=3,
                )
                img_confirm_btn = gr.Button("Confirm & classify", variant="primary", scale=1)
            img_result = gr.Markdown()
            img_btn.click(
                image_identify, [img, session_id, location],
                [img_prompt, pending_img, img_confirm_row],
            )
            img_confirm_btn.click(
                lambda pid, corr, sid, loc: _confirm("/classify/image/confirm", pid, corr, sid, loc),
                [pending_img, img_correction, session_id, location],
                [img_result, session_id],
            )

        with gr.Tab("🎤 Voice"):
            audio = gr.Audio(sources=["microphone", "upload"], type="filepath", label="Record or upload")
            voice_btn = gr.Button("Transcribe", variant="primary")
            voice_prompt = gr.Markdown()
            pending_voice = gr.State(None)
            with gr.Row(visible=False) as voice_confirm_row:
                voice_correction = gr.Textbox(
                    label="Correction (leave empty if the transcription is correct)", scale=3
                )
                voice_confirm_btn = gr.Button("Confirm & classify", variant="primary", scale=1)
            voice_result = gr.Markdown()
            voice_btn.click(
                voice_identify, [audio, session_id, location],
                [voice_prompt, pending_voice, voice_confirm_row],
            )
            voice_confirm_btn.click(
                lambda pid, corr, sid, loc: _confirm("/classify/voice/confirm", pid, corr, sid, loc),
                [pending_voice, voice_correction, session_id, location],
                [voice_result, session_id],
            )

        with gr.Tab("📦 Batch"):
            batch_in = gr.Textbox(label="Items (one per line, max 20)", lines=6)
            batch_btn = gr.Button("Classify all", variant="primary")
            batch_summary = gr.Markdown()
            batch_table = gr.Dataframe(
                headers=["Item", "Bin", "Category", "Recyclable", "Hazard"],
                interactive=False,
            )
            batch_btn.click(
                batch_classify, [batch_in, session_id, location], [batch_table, batch_summary]
            )

        with gr.Tab("🏭 Facilities"):
            with gr.Row():
                fac_city = gr.Textbox(label="City")
                fac_pin = gr.Textbox(label="Pincode")
                fac_cat = gr.Dropdown(CATEGORY_CHOICES, label="Category", value="")
            fac_btn = gr.Button("Search", variant="primary")
            fac_result = gr.Markdown()
            fac_btn.click(facility_search, [fac_city, fac_pin, fac_cat], [fac_result])

        gr.Markdown(f"<sub>Backend: `{BACKEND_URL}`</sub>")
    return demo


if __name__ == "__main__":
    build_ui().launch(server_name="0.0.0.0", server_port=int(os.environ.get("PORT", "7860")))
