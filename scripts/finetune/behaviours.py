"""Behaviour data — the part the v1 dataset was missing entirely.

The v1 set taught knowledge ("a banana peel is wet waste"). Gemma 4 already
knows that. What it does not know is how EcoBot is supposed to *act*:

  * refuse to guess when an item name is genuinely ambiguous,
  * ask one specific question and then resolve on the answer,
  * use retrieved RAG notes when they are relevant and ignore them when not,
  * hold the Indian bin colour mapping under pressure,
  * understand Hinglish and regional waste vocabulary,
  * decline politely when the input is not a waste item.

Every generator here is deterministic. No LLM API, no paid distillation —
the ground truth comes from curated tables and from `data/failure_set.json`,
which records 130 real misclassifications with their correct answers.
"""

from __future__ import annotations

import random
from typing import Any, Iterator

from schema import build_messages, make_answer

# --- Ambiguous items --------------------------------------------------------
# Each entry: the bare name a user might type, the question EcoBot should ask,
# and the two-or-more ways it resolves. These are the cases where v1 confidently
# emitted the wrong answer; `failure_set.json` is full of exactly this shape.

Resolution = tuple[str, str, str, str]  # (user reply, category, reason, prep hint)

AMBIGUOUS: list[tuple[str, str, str, list[Resolution]]] = [
    ("bottle", "dry_waste", "What is the bottle made of, and did it hold food, medicine, or a chemical?", [
        ("plastic water bottle", "dry_waste", "Clean PET bottles are accepted by every kabadiwala.", "Empty, rinse, crush flat, keep the cap on"),
        ("glass bottle", "dry_waste", "Clean glass is recyclable but must be kept separate so it does not shatter.", "Rinse and place upright, do not break"),
        ("cough syrup bottle", "hazardous", "Leftover medicine must not enter the dry stream or the drain.", "Return to a pharmacy take-back or a hospital drop box"),
        ("phenyl bottle", "hazardous", "Chemical residue makes the container hazardous regardless of the plastic type.", "Do not rinse into the sink, hand to a hazardous collection point"),
    ]),
    ("box", "dry_waste", "Is it a cardboard carton, a plastic container, or a thermocol packing box?", [
        ("cardboard box", "dry_waste", "Corrugated cardboard is high-value scrap for the kabadiwala.", "Flatten, remove tape and staples, keep dry"),
        ("thermocol box", "non_recyclable", "Expanded polystyrene has almost no resale value and is rejected by most ULBs.", "Break down to reduce volume, put it in the blue bin"),
        ("pizza box", "non_recyclable", "Grease soaks into the fibre and contaminates the whole paper bale.", "Tear off and recycle the clean lid, bin the greasy base"),
    ]),
    ("wrapper", "non_recyclable", "Is it a single-layer plastic wrapper or a shiny multi-layer packet like chips or gutkha?", [
        ("chips packet", "non_recyclable", "Metallised multi-layer plastic cannot be separated into its layers.", "Shake out crumbs, flatten, blue bin"),
        ("bread wrapper", "dry_waste", "Single-layer LDPE film is recyclable where film collection exists.", "Shake clean and bundle with other soft plastics"),
    ]),
    ("battery", "hazardous", "Is it a single-use cell like AA, or a rechargeable pack out of a phone or laptop?", [
        ("AA pencil cell", "hazardous", "Alkaline and zinc-carbon cells leak heavy metals into groundwater.", "Tape the terminals, drop at a battery collection bin"),
        ("laptop battery", "e_waste", "Lithium-ion packs are e-waste and are a fire risk when punctured.", "Do not puncture, hand to a CPCB-authorised e-waste collector"),
    ]),
    ("bulb", "e_waste", "Is it a filament bulb, a CFL tube, or an LED bulb?", [
        ("filament bulb", "non_recyclable", "A plain incandescent bulb has no circuit and no recoverable value.", "Wrap in paper so it does not cut anyone, blue bin"),
        ("CFL tube", "hazardous", "CFLs contain mercury vapour and must never be broken in a household bin.", "Keep intact, take to a mercury-waste collection point"),
        ("LED bulb", "e_waste", "LED bulbs contain a driver circuit, which makes them e-waste.", "Hand to an e-waste collector, do not smash"),
    ]),
    ("carpet", "construction", "Is it a small washable rug or wall-to-wall flooring being ripped out?", [
        ("old door mat", "non_recyclable", "A small synthetic mat is mixed-fibre reject.", "Shake out grit and put it in the blue bin"),
        ("wall to wall carpet removed during renovation", "construction", "Flooring removed during renovation falls under C&D waste rules.", "Roll and book a C&D collection slot with your ULB"),
    ]),
    ("bathroom products", "unknown", "Which item exactly — a shampoo bottle, a used razor, a toothbrush, or old sanitaryware?", [
        ("empty shampoo bottle", "dry_waste", "Rinsed HDPE bottles are accepted as dry recyclables.", "Rinse, remove the pump, crush"),
        ("used razor", "sanitary", "Blades are a sharps hazard for waste pickers.", "Wrap the head in thick paper, mark it, red bin"),
        ("old wash basin", "construction", "Ceramic sanitaryware is C&D waste, not dry recyclable.", "Book a C&D pickup, do not put in the blue bin"),
    ]),
    ("tube", "unknown", "Do you mean a toothpaste tube, a CFL tube light, or a cycle tyre tube?", [
        ("toothpaste tube", "non_recyclable", "Toothpaste tubes are aluminium-plastic laminate with paste residue.", "Squeeze empty, flatten, blue bin"),
        ("tube light", "hazardous", "Fluorescent tubes contain mercury and must stay unbroken.", "Keep intact and take to a hazardous drop-off"),
        ("cycle tube", "non_recyclable", "Rubber tubes are usually repaired or sold to a puncture shop rather than binned.", "Offer to a puncture repair shop before discarding"),
    ]),
    ("cup", "dry_waste", "Is it a clean paper cup, a used tea cup, or a kulhad?", [
        ("clean paper cup", "dry_waste", "Unused paper cups still count as clean fibre.", "Stack and keep dry"),
        ("used chai cup", "non_recyclable", "The plastic lining plus tea residue makes it a reject.", "Drain fully, blue bin"),
        ("kulhad", "wet_waste", "Unglazed clay is inert and breaks down; many ULBs accept it with wet waste.", "Break into pieces, green bin or garden soil"),
    ]),
    ("mask", "sanitary", "Is it a used disposable mask or an unused cloth one you are throwing out?", [
        ("used surgical mask", "sanitary", "Used masks are treated as sanitary waste after COVID-era ULB rules.", "Fold inwards, wrap in paper, red bin"),
        ("old cloth mask", "dry_waste", "Clean cloth can go with textile scrap.", "Wash before handing to a textile collector"),
    ]),
    ("packet", "non_recyclable", "Is it a milk packet, a shiny snack packet, or a paper packet?", [
        ("milk packet", "dry_waste", "Rinsed LDPE milk pouches are collected for recycling in most Indian cities.", "Cut open, rinse, dry, bundle"),
        ("gutkha packet", "non_recyclable", "Metallised sachets are multi-layer reject.", "Blue bin, never litter"),
    ]),
    ("charger", "e_waste", "Is the charger itself broken, or only the cable?", [
        ("broken phone charger", "e_waste", "Any adapter contains a circuit board and is e-waste.", "Hand to a CPCB-authorised e-waste collector"),
        ("frayed usb cable", "e_waste", "Cables carry recoverable copper and are collected with e-waste.", "Coil and give to an e-waste collector or a kabadiwala who buys copper"),
    ]),
    ("medicine", "hazardous", "Is it expired tablets, a syrup bottle, or used injection sharps?", [
        ("expired tablets", "hazardous", "Expired drugs must not be flushed or binned; they contaminate water.", "Return to a pharmacy take-back scheme"),
        ("used syringe", "hazardous", "Used needles and syringes are special care waste and a direct injury risk.", "Use a puncture-proof container, hand to a clinic"),
    ]),
    ("plant waste", "wet_waste", "Is it kitchen vegetable scraps or garden trimmings like branches?", [
        ("vegetable peels", "wet_waste", "Kitchen organics compost quickly.", "Drain excess water, green bin or home compost"),
        ("garden branches", "wet_waste", "Garden waste composts but needs shredding first.", "Chop into short lengths before composting"),
    ]),
    ("thermos", "unknown", "Is it a steel flask, a plastic one, or an electric kettle?", [
        ("steel flask", "dry_waste", "Stainless steel is high-value scrap metal.", "Sell to a kabadiwala by weight"),
        ("electric kettle", "e_waste", "Anything with a heating element and plug is e-waste.", "Hand to an e-waste collector"),
    ]),
]

# --- Hinglish and regional vocabulary ---------------------------------------
# Gemma 4 speaks 140+ languages, so we are anchoring vocabulary, not teaching a
# language. A handful of examples per term is enough to bind the word to the
# right category and stop the model translating "gattha" into something odd.

VERNACULAR: list[tuple[str, str, str, list[str]]] = [
    ("gatta / gattha (cardboard)", "dry_waste", "Gattha is corrugated cardboard and sells well to the kabadiwala.", ["Flatten and keep dry", "Weigh and sell as scrap"]),
    ("raddi (old newspaper)", "dry_waste", "Raddi is the classic kabadiwala item and is fully recyclable.", ["Bundle and tie", "Sell by weight"]),
    ("thermocol", "non_recyclable", "Thermocol is expanded polystyrene with almost no recycling route in India.", ["Break into small pieces", "Blue bin"]),
    ("sabzi ka chhilka (vegetable peels)", "wet_waste", "Vegetable peel is wet waste and composts easily.", ["Drain water", "Green bin or compost"]),
    ("agarbatti ash", "wet_waste", "Incense ash is inert organic matter suitable for compost or soil.", ["Cool completely", "Mix into garden soil"]),
    ("puja flowers / nirmalya", "wet_waste", "Offered flowers are organic and are increasingly composted rather than immersed.", ["Remove plastic and thread", "Green bin or temple compost"]),
    ("kulhad", "wet_waste", "Unglazed clay cups are inert and break down in soil.", ["Break into pieces", "Green bin"]),
    ("supari / gutkha pouch", "non_recyclable", "Metallised sachets are multi-layer plastic with no recycling route.", ["Flatten", "Blue bin"]),
    ("dabba (steel tiffin)", "dry_waste", "Steel is valuable scrap; sell it rather than binning it.", ["Clean and dry", "Sell to kabadiwala"]),
    ("plastic ki thaili (carry bag)", "dry_waste", "Clean single-layer carry bags are collected as soft plastic film.", ["Shake clean", "Bundle with other bags"]),
    ("tel ka dabba (used oil tin)", "dry_waste", "Tin plate is recyclable once the oil residue is drained.", ["Drain fully", "Wipe out and sell as metal scrap"]),
    ("kachra from sweeping (dust and grit)", "non_recyclable", "Sweeping dust is inert reject and cannot be composted or recycled.", ["Bag it so it does not blow about", "Blue bin"]),
    ("nariyal ka khol (coconut shell)", "wet_waste", "Coconut shell is biodegradable and is also used as fuel or craft material.", ["Dry it out", "Compost or give for fuel use"]),
    ("chunni / old clothes", "dry_waste", "Textiles are collected separately for reuse rather than landfilled.", ["Wash and fold", "Give to a textile collector or donate"]),
    ("bijli ka meter (old electricity meter)", "e_waste", "Meters contain circuit boards and are e-waste.", ["Do not dismantle", "Hand to a CPCB-authorised collector"]),
]

# --- Out-of-scope inputs ----------------------------------------------------
# Without these the model happily classifies "what is the weather" as dry_waste,
# because every training row it has ever seen ended in a classification.

OUT_OF_SCOPE: list[tuple[str, str, str]] = [
    # (what they typed, the warm reply, the question back to waste)
    ("what is the weather today", "Ha, I'm no weather app, I only know rubbish!", "Got anything you want to throw away?"),
    ("write me a poem", "Poems aren't my thing, but sorting waste is!", "What are you throwing away today?"),
    ("hello", "Hi there! I'm EcoBot, and I'll tell you which bin anything goes in.", "What are you throwing away?"),
    ("who is the prime minister of india", "That's outside my corner, I only do waste and recycling.", "Is there something you'd like to throw away?"),
    ("can you book me a cab", "I wish I could! I can only help with your waste, though.", "What have you got to throw away?"),
    ("2 + 2", "Maths isn't my strong point, I'm all about bins.", "What would you like to throw away?"),
    ("tell me a joke", "Why did the bottle go to the kabadiwala? It wanted a second life! Anyway, I'm better at bins than jokes.", "What are you throwing away today?"),
    ("how do I invest in stocks", "Money tips aren't my area, I stick to waste and recycling.", "Got anything to throw away?"),
    ("thanks", "Anytime! Glad I could help.", "Anything else you'd like to throw away?"),
    ("", "Oops, I didn't catch that.", "What would you like to throw away?"),
]

# Starters a person can tap after small talk; they are real items, so a tap is
# answered at once.
SCOPE_QUICK_REPLIES = ("Old phone charger", "Banana peel", "Pizza box")


PHRASINGS = (
    "{item}",
    "a {item}",
    "how do I throw away a {item}",
    "which bin for {item}?",
)


def ambiguity_rows(rng: random.Random) -> Iterator[dict]:
    """Low-confidence first turn, then the resolved follow-up as a 3-turn chat.

    The two-turn form is what makes this usable in the app: a single-shot
    "I am not sure" is a dead end, but a question the user can answer and a
    confident answer on the reply is a working conversation loop.
    """
    for item, guess, question, resolutions in AMBIGUOUS:
        ask = make_answer(
            guess,
            "This name maps to more than one material, so a confident call is not possible yet.",
            confidence="low",
            preparation_steps=[],
            clarification_question=question,
            item=item,
            quick_replies=[reply for reply, *_ in resolutions][:4],
        )
        # Same refusal-to-guess across several phrasings. A user does not type
        # a bare noun; they type "which bin for bottle?". Without this the
        # clarify behaviour only fires on the exact bare form.
        for template in PHRASINGS:
            yield build_messages(template.format(item=item), ask)

        for reply, category, reason, prep in resolutions:
            resolved = make_answer(
                category,
                reason,
                confidence="high",
                preparation_steps=[p.strip() for p in prep.split(",")],
                safety_notes=_hazard_note(category),
                special_facility_required=category in ("e_waste", "hazardous"),
            )
            # The follow-up turn: history holds the clarify exchange, so the
            # model learns to carry context across turns instead of restarting.
            yield build_messages(reply, resolved, history=[(f"Item: {item}", ask)])
        rng.random()  # keep the rng stream advancing deterministically


def vernacular_rows() -> Iterator[dict]:
    for term, category, reason, prep in VERNACULAR:
        answer = make_answer(
            category,
            reason,
            confidence="high",
            preparation_steps=prep,
            safety_notes=_hazard_note(category),
            special_facility_required=category in ("e_waste", "hazardous"),
        )
        yield build_messages(term, answer)


def out_of_scope_rows() -> Iterator[dict]:
    for text, reply, question in OUT_OF_SCOPE:
        answer = make_answer(
            "unknown",
            "This is not a waste item, so there is nothing to classify.",
            recyclable=False,
            confidence="low",
            clarification_question=question,
            reply=reply,
            quick_replies=SCOPE_QUICK_REPLIES,
        )
        yield build_messages(text or "(no input)", answer)


# --- Follow-ups in a chat ---------------------------------------------------
# The app passes the item just discussed as "Earlier item". These rows teach
# the model to use it when the new message points back ("and the lid?") and to
# ignore it when the message is a new item. They go to train only: a bare
# "and the lid?" cannot be scored without the line before it.

FollowUp = tuple[str, str, str, str, str, list[str]]
# (earlier item, what they typed, item answered, category, reply, steps)

FOLLOW_UPS: list[FollowUp] = [
    ("pizza box", "and the lid?", "pizza box lid", "dry_waste", "The clean lid is fine! It's just cardboard, so blue bin.", ["Tear it off the greasy base", "Keep it dry"]),
    ("pizza box", "what if it's totally clean?", "clean pizza box", "dry_waste", "A clean one is great, that's recyclable cardboard. Blue bin!", ["Flatten it", "Keep it dry"]),
    ("plastic water bottle", "and the cap?", "plastic bottle cap", "dry_waste", "Caps are plastic too, so keep them on and send them along. Blue bin.", ["Screw it back on the bottle"]),
    ("glass jar of pickle", "what about the metal lid?", "metal jar lid", "dry_waste", "Metal lids are good scrap. Blue bin, or sell them with your metal.", ["Wipe off the oil"]),
    ("old phone", "and its charger?", "phone charger", "e_waste", "The charger is e-waste too, so keep it with the phone for an e-waste collector.", ["Keep the cable with it", "Hand to a CPCB-authorised collector"]),
    ("old phone", "what about the box it came in?", "phone box", "dry_waste", "The cardboard box is easy, that one's recyclable. Blue bin.", ["Remove the plastic tray", "Flatten it"]),
    ("milk packet", "and if I don't wash it?", "unwashed milk packet", "non_recyclable", "Unwashed, the milk goes sour and spoils the rest, so it becomes a reject. Blue bin.", ["Next time, rinse and dry it"]),
    ("chai cup", "and a clean one?", "clean paper cup", "dry_waste", "A clean, dry paper cup can go in the blue bin.", ["Keep it dry"]),
    ("banana peel", "and the sticker on it?", "fruit sticker", "non_recyclable", "That tiny sticker is plastic, so peel it off for the blue bin.", ["Peel it off before composting"]),
    ("paint tin", "what if it's empty and dry?", "empty dry paint tin", "dry_waste", "Fully empty and dried out, the metal tin can be recycled. Blue bin.", ["Make sure no wet paint is left"]),
    ("pizza box", "banana peel", "banana peel", "wet_waste", "Banana peel is easy, it goes in the green wet-waste bin.", ["Compost it if you can"]),
    ("old phone", "used AA battery", "used AA battery", "hazardous", "Careful with that battery, it's hazardous. Keep it out of the regular bins.", ["Tape both ends", "Hand to a hazardous-waste collection point"]),
]


# More small talk, train-only like the follow-ups: adding rows to
# OUT_OF_SCOPE would reshuffle the held-out split.
CHAT_SMALL_TALK: list[tuple[str, str, str]] = [
    ("hi", "Hey! Good to see you.", "What can I help you throw away?"),
    ("who are you", "I'm EcoBot! I tell you which bin your waste goes in, right here on your phone.", "What are you throwing away?"),
]


def chat_rows() -> Iterator[dict]:
    """Train-only chat behaviour: extra small talk, then the follow-ups."""
    for text, reply, question in CHAT_SMALL_TALK:
        yield build_messages(text, make_answer(
            "unknown",
            "This is not a waste item, so there is nothing to classify.",
            recyclable=False,
            confidence="low",
            clarification_question=question,
            reply=reply,
            quick_replies=SCOPE_QUICK_REPLIES,
        ))
    yield from follow_up_rows()


def follow_up_rows() -> Iterator[dict]:
    for earlier, text, item, category, reply, steps in FOLLOW_UPS:
        answer = make_answer(
            category,
            f"Answered as {item}, following on from {earlier}.",
            confidence="high",
            preparation_steps=steps,
            safety_notes=_hazard_note(category),
            special_facility_required=category in ("e_waste", "hazardous"),
            item=item,
            reply=reply,
        )
        yield build_messages(text, answer, earlier_item=earlier)


def _hazard_note(category: str) -> str | None:
    return {
        "hazardous": "Keep away from children and never pour into a drain.",
        "e_waste": "Do not burn or dismantle at home.",
        "sanitary": "Wrap before disposal to protect waste handlers.",
    }.get(category)
