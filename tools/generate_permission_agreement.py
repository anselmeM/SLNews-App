"""Generate the one-page content-permission agreement for publisher outreach.

Run with the bundled Python (python-docx is provided there):

    python tools/generate_permission_agreement.py

Output: store/play/legal/CONTENT-PERMISSION-AGREEMENT.docx
Convert to PDF with the office tool, or Word/LibreOffice.
"""

from __future__ import annotations

import pathlib

from docx import Document
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.shared import Cm, Pt, RGBColor

OUT = pathlib.Path("store/play/legal/CONTENT-PERMISSION-AGREEMENT.docx")

INK = RGBColor(0x11, 0x18, 0x27)
MUTED = RGBColor(0x5B, 0x64, 0x74)
ACCENT = RGBColor(0x1F, 0x4F, 0xD8)


def add_para(doc, text="", size=9.5, bold=False, color=INK, space_after=2):
    p = doc.add_paragraph()
    run = p.add_run(text)
    run.font.size = Pt(size)
    run.font.bold = bold
    run.font.color.rgb = color
    p.paragraph_format.space_after = Pt(space_after)
    p.paragraph_format.space_before = Pt(0)
    return p


def add_heading(doc, text):
    p = doc.add_paragraph()
    run = p.add_run(text)
    run.font.size = Pt(10.5)
    run.font.bold = True
    run.font.color.rgb = ACCENT
    p.paragraph_format.space_before = Pt(7)
    p.paragraph_format.space_after = Pt(2)
    return p


def add_scope(doc, label):
    p = doc.add_paragraph()
    p.paragraph_format.left_indent = Cm(0.4)
    p.paragraph_format.space_after = Pt(1)
    run = p.add_run("☐   " + label)
    run.font.size = Pt(9.5)
    run.font.color.rgb = INK
    return p


def build() -> None:
    doc = Document()
    section = doc.sections[0]
    section.page_height = Cm(29.7)
    section.page_width = Cm(21.0)
    section.top_margin = Cm(1.6)
    section.bottom_margin = Cm(1.4)
    section.left_margin = Cm(1.9)
    section.right_margin = Cm(1.9)

    style = doc.styles["Normal"]
    style.font.name = "Calibri"
    style.font.size = Pt(9.5)

    title = doc.add_paragraph()
    title.alignment = WD_ALIGN_PARAGRAPH.LEFT
    run = title.add_run("Content permission agreement")
    run.font.size = Pt(17)
    run.font.bold = True
    run.font.color.rgb = INK
    title.paragraph_format.space_after = Pt(1)

    add_para(
        doc,
        "SLNews mobile app · one-page permission for headlines, excerpts and images",
        size=9,
        color=MUTED,
        space_after=8,
    )

    add_heading(doc, "Parties")
    add_para(
        doc,
        "SLNews, operated by [Legal entity name], [address], Sierra Leone (\u201cSLNews\u201d), and",
    )
    add_para(
        doc,
        "[Publisher name], [address], represented by [name], [title] (\u201cPublisher\u201d).",
        space_after=4,
    )

    add_heading(doc, "1. Permission")
    add_para(
        doc,
        "Publisher grants SLNews a non-exclusive, revocable, royalty-free permission to use the "
        "following content from Publisher\u2019s website in the SLNews Android app and its preview "
        "surfaces (tick what applies):",
        space_after=2,
    )
    for item in (
        "Headlines",
        "Excerpts of up to 280 characters",
        "One story image per article, credited as agreed",
        "The first two paragraphs of an article",
        "Full article text",
    ):
        add_scope(doc, item)

    add_heading(doc, "2. Attribution and links")
    add_para(
        doc,
        "SLNews will identify Publisher by name (or the agreed credit line) on every item and "
        "link to the original article URL. SLNews will not alter the meaning of a headline or "
        "excerpt, and will not use Publisher content in advertising without written consent.",
    )

    add_heading(doc, "3. Limits")
    add_para(
        doc,
        "SLNews will not bypass paywalls, registration walls or robots restrictions, and will "
        "not sublicense Publisher content. Nothing in this agreement transfers ownership: "
        "copyright remains with Publisher.",
    )

    add_heading(doc, "4. Removal and revocation")
    add_para(
        doc,
        "Publisher may revoke this permission, or ask for any item to be removed, at any time by "
        "email to [contact email]. SLNews will remove the content within 48 hours and record the "
        "request.",
    )

    add_heading(doc, "5. Data")
    add_para(
        doc,
        "On request, SLNews will share aggregate reader and referral data for Publisher\u2019s "
        "content.",
    )

    add_heading(doc, "6. Term and fee")
    add_para(
        doc,
        "This agreement starts on the date signed and continues until revoked under clause 4. "
        "No fee is payable by either party.",
    )

    add_heading(doc, "7. Governing law")
    add_para(doc, "This agreement is governed by the laws of Sierra Leone.", space_after=6)

    add_heading(doc, "Signatures")
    table = doc.add_table(rows=3, cols=2)
    table.autofit = True
    labels = (("For SLNews", "For Publisher"), ("Name / title:", "Name / title:"), ("Signature / date:", "Signature / date:"))
    for row, (left, right) in zip(table.rows, labels):
        for cell, text in zip(row.cells, (left, right)):
            cell.text = ""
            p = cell.paragraphs[0]
            run = p.add_run(text)
            run.font.size = Pt(9)
            run.font.color.rgb = MUTED

    note = doc.add_paragraph()
    note.paragraph_format.space_before = Pt(8)
    run = note.add_run(
        "Template for discussion, not legal advice. Have counsel review before signature. "
        "A one-line email confirming the same scope is also acceptable to SLNews."
    )
    run.font.size = Pt(8)
    run.font.italic = True
    run.font.color.rgb = MUTED

    doc.core_properties.title = "SLNews content permission agreement"
    doc.core_properties.author = "SLNews"
    OUT.parent.mkdir(parents=True, exist_ok=True)
    doc.save(OUT)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    build()
