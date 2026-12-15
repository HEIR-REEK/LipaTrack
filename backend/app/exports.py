from datetime import date
from io import BytesIO
from typing import Literal
from uuid import UUID
from xml.sax.saxutils import escape as xml_escape
import zipfile

from fastapi import APIRouter, HTTPException, Response

from .dependencies import DB, current
from .models import Audit
from .notifications_worker import today_nairobi
from .reports import (
    borrowings_report,
    debts_report,
    inventory_report,
    repayments_report,
    sales_report,
)
from fastapi import Depends
from typing import Annotated

router = APIRouter(prefix="/api/v1/reports")
Reader = Annotated[tuple, Depends(current)]


def _safe_ascii(text: str) -> str:
    return text.encode("latin-1", "replace").decode("latin-1")


def _pdf_escape(text: str) -> str:
    cleaned = _safe_ascii(text).replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
    return cleaned.replace("\r", " ").replace("\n", " ")


def build_pdf(
    title: str, subtitle: str, headers: list[str], rows: list[list[str]]
) -> bytes:
    """Build a valid multi-page landscape A4 PDF 1.4 using stdlib only."""
    page_w, page_h = 842, 595
    margin_x, top_y, bottom_y = 36, 558, 40
    line_h = 15
    usable_w = page_w - 2 * margin_x
    col_count = max(1, len(headers))
    col_w = usable_w / col_count
    max_chars = max(8, int(col_w / 5.1))

    def clip(val: str) -> str:
        s = str(val)
        return s if len(s) <= max_chars else s[: max_chars - 1] + "."

    pages_streams: list[bytes] = []
    idx = 0
    page_num = 1
    while idx < len(rows) or page_num == 1:
        cmds: list[str] = ["BT"]
        y = top_y
        cmds.append(f"/F2 15 Tf {margin_x} {y} Td ({_pdf_escape(title)}) Tj")
        y -= 18
        cmds.append(
            f"/F1 9 Tf 0 -18 Td ({_pdf_escape(subtitle + f'  |  Page {page_num}')}) Tj"
        )
        cmds.append("ET")
        y -= 18

        # Header row
        cmds.append("0.88 0.96 0.93 rg")
        cmds.append(f"{margin_x} {y - 4} {usable_w} {line_h + 4} re f")
        cmds.append("0.03 0.24 0.21 rg")
        for c, h in enumerate(headers):
            x = margin_x + c * col_w + 3
            cmds.append(f"BT /F2 8.5 Tf {x:.1f} {y + 1} Td ({_pdf_escape(clip(h))}) Tj ET")
        y -= line_h + 6

        # Data rows
        cmds.append("0.08 0.14 0.22 rg")
        if not rows:
            cmds.append(
                f"BT /F1 9 Tf {margin_x + 3} {y} Td (No records in this report.) Tj ET"
            )
            idx = len(rows)
        else:
            while idx < len(rows) and y >= bottom_y:
                row = rows[idx]
                for c in range(col_count):
                    val = row[c] if c < len(row) else ""
                    x = margin_x + c * col_w + 3
                    cmds.append(
                        f"BT /F1 8 Tf {x:.1f} {y} Td ({_pdf_escape(clip(val))}) Tj ET"
                    )
                y -= line_h
                idx += 1

        pages_streams.append("\n".join(cmds).encode("latin-1"))
        page_num += 1
        if idx >= len(rows):
            break

    # PDF objects: 1=Catalog, 2=Pages, 3=Helvetica, 4=Helvetica-Bold, then pairs (Page, Content)
    objects: list[bytes] = [b"", b"", b"", b""]
    page_ids: list[int] = []
    for stream in pages_streams:
        page_obj_id = len(objects) + 1
        content_obj_id = page_obj_id + 1
        page_ids.append(page_obj_id)
        page_dict = (
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {page_w} {page_h}] "
            f"/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> "
            f"/Contents {content_obj_id} 0 R >>"
        ).encode("ascii")
        content_dict = (
            f"<< /Length {len(stream)} >>\nstream\n".encode("ascii")
            + stream
            + b"\nendstream"
        )
        objects.append(page_dict)
        objects.append(content_dict)

    kids = " ".join(f"{pid} 0 R" for pid in page_ids)
    objects[0] = b"<< /Type /Catalog /Pages 2 0 R >>"
    objects[1] = f"<< /Type /Pages /Kids [{kids}] /Count {len(page_ids)} >>".encode(
        "ascii"
    )
    objects[2] = b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    objects[3] = b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>"

    buf = BytesIO()
    buf.write(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for num, obj in enumerate(objects, start=1):
        offsets.append(buf.tell())
        buf.write(f"{num} 0 obj\n".encode("ascii"))
        buf.write(obj)
        buf.write(b"\nendobj\n")
    xref_pos = buf.tell()
    buf.write(f"xref\n0 {len(objects) + 1}\n".encode("ascii"))
    buf.write(b"0000000000 65535 f \n")
    for off in offsets[1:]:
        buf.write(f"{off:010d} 00000 n \n".encode("ascii"))
    buf.write(
        f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n".encode(
            "ascii"
        )
    )
    return buf.getvalue()


def _col_letter(index: int) -> str:
    result = ""
    n = index + 1
    while n > 0:
        n, rem = divmod(n - 1, 26)
        result = chr(65 + rem) + result
    return result


def _sanitize_cell(value: str) -> str:
    if value and value[0] in ("=", "+", "-", "@", "\t", "\r"):
        return "'" + value
    return value


def build_xlsx(
    sheet_name: str, headers: list[str], rows: list[list[str | int]]
) -> bytes:
    """Build a valid Excel .xlsx workbook using stdlib zipfile + OOXML."""
    safe_sheet = "".join(c for c in sheet_name if c not in r'[]:*?/\"<>|')[:31] or "Report"
    all_rows = [headers] + rows
    xml_rows: list[str] = []
    for r_idx, row in enumerate(all_rows, start=1):
        cells: list[str] = []
        for c_idx, raw in enumerate(row):
            ref = f"{_col_letter(c_idx)}{r_idx}"
            if r_idx > 1 and isinstance(raw, int) and not isinstance(raw, bool):
                cells.append(f'<c r="{ref}"><v>{raw}</v></c>')
            else:
                text = xml_escape(_sanitize_cell(str(raw)))
                style = ' s="1"' if r_idx == 1 else ""
                cells.append(
                    f'<c r="{ref}" t="inlineStr"{style}><is><t>{text}</t></is></c>'
                )
        xml_rows.append(f'<row r="{r_idx}">{"".join(cells)}</row>')

    sheet_xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        f'<sheetData>{"".join(xml_rows)}</sheetData>'
        "</worksheet>"
    )
    workbook_xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        f'<sheets><sheet name="{xml_escape(safe_sheet)}" sheetId="1" r:id="rId1"/></sheets>'
        "</workbook>"
    )
    wb_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        "</Relationships>"
    )
    styles_xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
        "</styleSheet>"
    )
    root_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        "</Relationships>"
    )
    content_types = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        "</Types>"
    )

    buf = BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("[Content_Types].xml", content_types)
        zf.writestr("_rels/.rels", root_rels)
        zf.writestr("xl/workbook.xml", workbook_xml)
        zf.writestr("xl/_rels/workbook.xml.rels", wb_rels)
        zf.writestr("xl/styles.xml", styles_xml)
        zf.writestr("xl/worksheets/sheet1.xml", sheet_xml)
    return buf.getvalue()


def _report_table(
    report: str,
    db: DB,
    ctx: tuple,
    period: Literal["daily", "weekly", "monthly"],
    start: date | None,
    end: date | None,
    status: Literal["UNPAID", "PARTIALLY_PAID", "PAID"] | None,
    overdue_only: bool,
    low_stock_only: bool,
    customer_id: UUID | None,
) -> tuple[str, str, list[str], list[list[str | int]]]:
    business_name = ctx[1].name
    role = ctx[2]
    if report == "inventory":
        if role not in ("Owner", "Manager", "Storekeeper"):
            raise HTTPException(403, "Access denied")
        data = inventory_report(db, ctx, low_stock_only=low_stock_only)
        subtitle = (
            f"{business_name} | Products: {data['totals']['product_count']} | "
            f"Low stock: {data['totals']['low_stock_count']} | "
            f"Cost: KSh {data['totals']['cost_value']} | Retail: KSh {data['totals']['retail_value']}"
        )
        headers = [
            "Product",
            "Category",
            "Stock",
            "Unit",
            "Threshold",
            "Cost (KSh)",
            "Price (KSh)",
            "Cost Value",
            "Retail Value",
        ]
        rows = [
            [
                p["name"],
                p["category"],
                p["quantity"],
                p["unit"],
                p["threshold"],
                p["cost"],
                p["price"],
                p["cost_value"],
                p["retail_value"],
            ]
            for p in data["products"]
        ]
        return f"LipaTrack Inventory Report", subtitle, headers, rows

    if role not in ("Owner", "Manager"):
        raise HTTPException(403, "Access denied")

    if report == "sales":
        data = sales_report(db, ctx, period=period, start=start, end=end)
        subtitle = (
            f"{business_name} | {data['period']} ({data['start']} to {data['end']}) | "
            f"Total: KSh {data['totals']['total']} | Cash: KSh {data['totals']['cash']} | "
            f"Credit: KSh {data['totals']['credit']}"
        )
        headers = ["Period", "Sales", "Cash (KSh)", "Credit (KSh)", "Discount (KSh)", "Total (KSh)"]
        rows = [
            [b["period"], b["sales_count"], b["cash"], b["credit"], b["discount"], b["total"]]
            for b in data["buckets"]
        ]
        return "LipaTrack Sales Report", subtitle, headers, rows

    if report == "debts":
        data = debts_report(db, ctx, status=status, overdue_only=overdue_only)
        subtitle = (
            f"{business_name} | Outstanding: KSh {data['totals']['outstanding']} | "
            f"Overdue (>{data['overdue_days']}d): {data['totals']['overdue_count']} "
            f"(KSh {data['totals']['overdue_amount']})"
        )
        headers = ["Customer", "Status", "Overdue", "Age (d)", "Original (KSh)", "Paid (KSh)", "Balance (KSh)"]
        rows = [
            [
                d["customer_name"],
                d["status"],
                "YES" if d["overdue"] else "NO",
                d["age_days"],
                d["original_amount"],
                d["amount_paid"],
                d["balance"],
            ]
            for d in data["debts"]
        ]
        return "LipaTrack Debts Report", subtitle, headers, rows

    if report == "borrowings":
        data = borrowings_report(db, ctx)
        subtitle = (
            f"{business_name} | Active: {data['totals']['active_loans']} | "
            f"Overdue: {data['totals']['overdue_loans']} | "
            f"Units out: {data['totals']['total_outstanding_units']}"
        )
        headers = ["Item", "Customer", "Due Date", "Status", "Borrowed", "Good", "Damaged", "Missing", "Out"]
        rows = [
            [
                b["item_name"],
                b["customer_name"],
                b["due_date"],
                b["status"],
                b["quantity"],
                b["returned_good"],
                b["returned_damaged"],
                b["returned_missing"],
                b["outstanding"],
            ]
            for b in data["borrowings"]
        ]
        return "LipaTrack Borrowed Items Report", subtitle, headers, rows

    if report == "repayments":
        data = repayments_report(
            db, ctx, start=start, end=end, customer_id=customer_id
        )
        subtitle = (
            f"{business_name} | {data['start']} to {data['end']} | "
            f"Total: KSh {data['totals']['total']} | Cash: KSh {data['totals']['cash']} | "
            f"M-Pesa: KSh {data['totals']['mpesa']}"
        )
        headers = ["Date", "Customer", "Method", "Verification", "Reference", "Amount (KSh)"]
        rows = [
            [
                r["created_at"].isoformat()[:19].replace("T", " "),
                r["customer_name"],
                r["method"],
                "Provider verified"
                if r["verification"] == "PROVIDER_VERIFIED"
                else "Manual",
                r["reference"] or "",
                r["amount"],
            ]
            for r in data["repayments"]
        ]
        return "LipaTrack Repayments Report", subtitle, headers, rows

    raise HTTPException(404, "Unknown report")


@router.get("/{report}/export")
def export_report(
    report: Literal["sales", "debts", "inventory", "borrowings", "repayments"],
    db: DB,
    ctx: Reader,
    format: Literal["pdf", "xlsx"] = "pdf",
    period: Literal["daily", "weekly", "monthly"] = "daily",
    start: date | None = None,
    end: date | None = None,
    status: Literal["UNPAID", "PARTIALLY_PAID", "PAID"] | None = None,
    overdue_only: bool = False,
    low_stock_only: bool = False,
    customer_id: UUID | None = None,
):
    title, subtitle, headers, rows = _report_table(
        report,
        db,
        ctx,
        period,
        start,
        end,
        status,
        overdue_only,
        low_stock_only,
        customer_id,
    )
    user, business, _ = ctx
    db.add(
        Audit(
            business_id=business.id,
            user_id=user.id,
            action=f"report.exported:{report}:{format}",
        )
    )
    db.commit()

    filename = f"lipatrack-{report}-{today_nairobi().isoformat()}.{format}"
    if format == "pdf":
        payload = build_pdf(
            title, subtitle, headers, [[str(cell) for cell in row] for row in rows]
        )
        media = "application/pdf"
    else:
        payload = build_xlsx(report.capitalize(), headers, rows)
        media = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

    return Response(
        content=payload,
        media_type=media,
        headers={
            "Content-Disposition": f'attachment; filename="{filename}"',
            "X-Content-Type-Options": "nosniff",
        },
    )
