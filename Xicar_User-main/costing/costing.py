from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, HRFlowable
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.units import inch
from reportlab.lib import colors
from reportlab.lib.pagesizes import letter
from reportlab.lib.enums import TA_CENTER, TA_LEFT

file_path = "xicar_cost_projection.pdf"

# ── Colors ──
DARK = colors.HexColor("#1a1a2e")
ACCENT = colors.HexColor("#0f3460")
HIGHLIGHT = colors.HexColor("#e94560")
LIGHT_BG = colors.HexColor("#f5f5f5")
WHITE = colors.white
HEADER_BG = colors.HexColor("#16213e")
ROW_ALT = colors.HexColor("#eef2f7")
TOTAL_BG = colors.HexColor("#dce8f5")

# ── Styles ──
styles = getSampleStyleSheet()

title_style = ParagraphStyle(
    "CustomTitle", parent=styles["Title"],
    fontSize=26, textColor=DARK, spaceAfter=4,
    fontName="Helvetica-Bold", alignment=TA_CENTER
)

subtitle_style = ParagraphStyle(
    "Subtitle", parent=styles["Normal"],
    fontSize=11, textColor=colors.HexColor("#555555"),
    alignment=TA_CENTER, spaceAfter=20
)

section_style = ParagraphStyle(
    "Section", parent=styles["Heading2"],
    fontSize=14, textColor=ACCENT, spaceBefore=20,
    spaceAfter=8, fontName="Helvetica-Bold"
)

body_style = ParagraphStyle(
    "Body", parent=styles["BodyText"],
    fontSize=10, textColor=colors.HexColor("#333333"),
    leading=16, spaceAfter=6
)

bullet_style = ParagraphStyle(
    "Bullet", parent=body_style,
    leftIndent=20, bulletIndent=8,
    spaceBefore=2, spaceAfter=2
)

note_style = ParagraphStyle(
    "Note", parent=body_style,
    fontSize=9, textColor=colors.HexColor("#777777"),
    spaceBefore=12
)

# ── Content ──
story = []

# Title block
story.append(Spacer(1, 30))
story.append(Paragraph("XICAR", title_style))
story.append(Paragraph("App Infrastructure Cost Projection", subtitle_style))
story.append(HRFlowable(width="80%", thickness=2, color=HIGHLIGHT, spaceAfter=20))

# Intro
story.append(Paragraph("Overview", section_style))
story.append(Paragraph(
    "Estimated monthly and annual infrastructure costs for the XICAR ride-hailing platform "
    "based on projected user growth. Monthly costs cover SMS OTP (Movider), backend hosting (Render), "
    "and Firebase Cloud Functions. Fixed annual costs are listed separately.",
    body_style
))

# Assumptions
story.append(Paragraph("Assumptions", section_style))
bullets = [
    "Movider SMS OTP: <b>$0.0035</b> per SMS",
    "Each user triggers at least <b>1 OTP</b> per month (login/register)",
    "Render hosting: currently <b>$60/mo</b> at ~20 users (testing phase), scales up with traffic",
    "Firebase Cloud Functions: currently <b>free tier</b>, minimal cost even at scale",
]
for b in bullets:
    story.append(Paragraph(f"&bull; {b}", bullet_style))

# ─── Fixed Annual Costs (separate section) ───
story.append(Spacer(1, 10))
story.append(Paragraph("Fixed Annual Costs", section_style))

annual_data = [
    ["Item", "Cost", "Billing"],
    ["Apple Developer Program", "$100", "Per Year"],
]
annual_table = Table(annual_data, colWidths=[2.5*inch, 1.2*inch, 1.5*inch])
annual_table.setStyle(TableStyle([
    ("BACKGROUND",    (0, 0), (-1, 0), HEADER_BG),
    ("TEXTCOLOR",     (0, 0), (-1, 0), WHITE),
    ("FONTNAME",      (0, 0), (-1, 0), "Helvetica-Bold"),
    ("FONTSIZE",      (0, 0), (-1, 0), 10),
    ("TOPPADDING",    (0, 0), (-1, 0), 10),
    ("BOTTOMPADDING", (0, 0), (-1, 0), 10),
    ("FONTNAME",      (0, 1), (-1, -1), "Helvetica"),
    ("FONTSIZE",      (0, 1), (-1, -1), 10),
    ("TOPPADDING",    (0, 1), (-1, -1), 8),
    ("BOTTOMPADDING", (0, 1), (-1, -1), 8),
    ("ALIGN",         (0, 0), (-1, -1), "CENTER"),
    ("VALIGN",        (0, 0), (-1, -1), "MIDDLE"),
    ("GRID",          (0, 0), (-1, -1), 0.5, colors.HexColor("#cccccc")),
    ("LINEBELOW",     (0, 0), (-1, 0), 2, ACCENT),
    ("BACKGROUND",    (0, 1), (-1, 1), WHITE),
]))
story.append(annual_table)
story.append(Paragraph(
    "* This is a one-time annual payment to Apple. It does not change regardless of user count.",
    note_style
))

# ─── Monthly Scaling Costs ───
story.append(Spacer(1, 10))
story.append(Paragraph("Monthly Scaling Costs", section_style))
story.append(Paragraph(
    "Based on current spending: Render is already <b>$60/mo</b> with ~20 test users. "
    "As users grow, hosting and compute costs increase significantly.",
    body_style
))

# Realistic scaling: $60/mo base at ~20 users already
# Firebase is free tier right now, only starts costing at scale
users =          [10_000,  50_000,  100_000,  599_000,  1_000_000]
render_costs =   [150,     300,     500,      1_500,    2_500]
firebase_costs = [0,       10,      25,       80,       150]
sms_rate = 0.0035

header = ["Users", "SMS (Movider)", "Hosting (Render)", "Firebase", "Total / Month"]
data = [header]

for i, u in enumerate(users):
    sms = u * sms_rate
    total = sms + render_costs[i] + firebase_costs[i]
    data.append([
        f"{u:,}",
        f"${sms:,.2f}",
        f"${render_costs[i]:,}",
        f"${firebase_costs[i]:,}",
        f"${total:,.2f}",
    ])

col_widths = [1.2*inch, 1.2*inch, 1.3*inch, 1.1*inch, 1.3*inch]
table = Table(data, colWidths=col_widths)

style_cmds = [
    # Header
    ("BACKGROUND",    (0, 0), (-1, 0), HEADER_BG),
    ("TEXTCOLOR",     (0, 0), (-1, 0), WHITE),
    ("FONTNAME",      (0, 0), (-1, 0), "Helvetica-Bold"),
    ("FONTSIZE",      (0, 0), (-1, 0), 10),
    ("BOTTOMPADDING", (0, 0), (-1, 0), 10),
    ("TOPPADDING",    (0, 0), (-1, 0), 10),

    # Body
    ("FONTNAME",      (0, 1), (-1, -1), "Helvetica"),
    ("FONTSIZE",      (0, 1), (-1, -1), 9.5),
    ("TOPPADDING",    (0, 1), (-1, -1), 7),
    ("BOTTOMPADDING", (0, 1), (-1, -1), 7),

    # Alignment
    ("ALIGN",         (0, 0), (-1, -1), "CENTER"),
    ("VALIGN",        (0, 0), (-1, -1), "MIDDLE"),

    # Grid
    ("GRID",          (0, 0), (-1, -1), 0.5, colors.HexColor("#cccccc")),
    ("LINEBELOW",     (0, 0), (-1, 0), 2, ACCENT),

    # Total column bold + colored
    ("FONTNAME",      (-1, 1), (-1, -1), "Helvetica-Bold"),
    ("TEXTCOLOR",     (-1, 1), (-1, -1), ACCENT),
]

# Alternating row colors
for row in range(1, len(data)):
    bg = ROW_ALT if row % 2 == 0 else WHITE
    style_cmds.append(("BACKGROUND", (0, row), (-1, row), bg))

table.setStyle(TableStyle(style_cmds))
story.append(table)

# Current spend reference
story.append(Spacer(1, 8))
story.append(Paragraph(
    "* Current testing phase (~20 users): Render = <b>$60/mo</b>. "
    "Monthly costs above do <b>not</b> include the $100/year Apple Developer fee.",
    note_style
))

# ── Build ──
doc = SimpleDocTemplate(
    file_path, pagesize=letter,
    leftMargin=0.75*inch, rightMargin=0.75*inch,
    topMargin=0.5*inch, bottomMargin=0.5*inch
)
doc.build(story)