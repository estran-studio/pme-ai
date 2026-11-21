"""Serveur MCP : outils que les agents de gestion appellent pour lire/écrire
dans Odoo.

Les docstrings sont lues par le LLM : elles disent QUAND déclencher chaque outil.

Sécurité, en plus des droits Odoo du compte de service :
  * Lecture seule tant que ODOO_WRITE_MODELS est vide.
  * Sinon l'écriture est limitée à cette liste blanche de modèles et reste en
    BROUILLON : aucun outil ne valide ni ne poste, et toute écriture du champ
    `state` est refusée.
"""

from __future__ import annotations

import datetime as _dt
import json
import os

from mcp.server.fastmcp import FastMCP

from .odoo import Odoo, OdooError

mcp = FastMCP("odoo-gestion", host="0.0.0.0", port=8000)
odoo = Odoo()

WRITE_MODELS = {m.strip() for m in os.environ.get("ODOO_WRITE_MODELS", "").split(",") if m.strip()}
PUBLIC_URL = os.environ.get("ODOO_PUBLIC_URL", "").rstrip("/")


def _fmt(obj) -> str:
    return json.dumps(obj, ensure_ascii=False, indent=2, default=str)


def _link(model: str, rec_id: int) -> str:
    if not PUBLIC_URL:
        return ""
    return f"\n🔗 {PUBLIC_URL}/odoo/{model}/{rec_id}"


def _today() -> str:
    return _dt.date.today().isoformat()


def _write_guard(model: str, values: dict) -> str | None:
    """Retourne un message d'erreur si l'écriture est interdite, sinon None."""
    if not WRITE_MODELS:
        return "❌ Écriture désactivée. Demande à l'admin de l'activer."
    if model not in WRITE_MODELS:
        return f"❌ Modèle « {model} » hors liste blanche d'écriture."
    if "state" in values:
        return "❌ Refusé : changer l'état d'une pièce (confirmer, valider, poster) reste manuel dans Odoo."
    return None


# ─────────────────────────── Lecture générique ───────────────────────────


@mcp.tool()
def odoo_search(model: str, domain: list | None = None, fields: list[str] | None = None, limit: int = 50) -> str:
    """Recherche/lecture générique dans Odoo (search_read).

    À utiliser pour toute question sur des données Odoo sans outil dédié.
    `domain` est un domaine Odoo classique, ex.
    [["move_type","=","out_invoice"],["state","=","posted"]].

    Args:
        model: nom technique du modèle, ex. "account.move", "res.partner", "sale.order".
        domain: filtre Odoo (liste de conditions). [] ou omis = tout.
        fields: champs à retourner. Vide = sous-ensemble par défaut d'Odoo.
        limit: nombre max d'enregistrements (défaut 50).
    """
    try:
        return _fmt(odoo.search_read(model, domain, fields, limit))
    except OdooError as exc:
        return f"❌ {exc}"


@mcp.tool()
def odoo_count(model: str, domain: list | None = None) -> str:
    """Compte les enregistrements correspondant à un domaine (sans les charger).

    À utiliser pour des chiffres agrégés ("combien de factures impayées ?").

    Args:
        model: modèle technique, ex. "account.move".
        domain: filtre Odoo. [] = tout.
    """
    try:
        return f"{odoo.search_count(model, domain)} enregistrement(s)."
    except OdooError as exc:
        return f"❌ {exc}"


@mcp.tool()
def odoo_fields(model: str) -> str:
    """Liste les champs d'un modèle Odoo (nom technique, libellé, type, relation).

    À utiliser AVANT odoo_search/odoo_create quand tu ne connais pas la structure
    exacte du modèle dans CETTE instance (champs personnalisés possibles).

    Args:
        model: modèle technique, ex. "account.move".
    """
    try:
        fields = odoo.fields_get(model)
        compact = {
            k: {"label": v.get("string"), "type": v.get("type"), "relation": v.get("relation")}
            for k, v in sorted(fields.items())
        }
        return _fmt(compact)
    except OdooError as exc:
        return f"❌ {exc}"


@mcp.tool()
def find_partner(name: str, limit: int = 10) -> str:
    """Trouve un contact/client/fournisseur (res.partner) par nom ou courriel.

    À utiliser pour résoudre un nom en partner_id avant de créer une facture/devis.

    Args:
        name: fragment de nom, courriel ou raison sociale.
        limit: max de résultats (défaut 10).
    """
    domain = ["|", ("name", "ilike", name), ("email", "ilike", name)]
    try:
        rows = odoo.search_read(
            "res.partner", domain, ["id", "name", "email", "phone", "is_company", "vat"], limit
        )
        return _fmt(rows) if rows else f"Aucun partenaire ne correspond à « {name} »."
    except OdooError as exc:
        return f"❌ {exc}"


# ─────────────────────────── Finance / Compta ───────────────────────────

_MOVE_FIELDS = [
    "id", "name", "partner_id", "invoice_date", "invoice_date_due",
    "amount_total", "amount_residual", "currency_id", "state", "payment_state", "move_type",
]


@mcp.tool()
def list_invoices(kind: str = "customer", state: str = "posted", unpaid_only: bool = False, limit: int = 50) -> str:
    """Liste des factures (account.move) avec montant, échéance et statut de paiement.

    À utiliser pour "montre mes factures clients", "factures fournisseurs ouvertes", etc.

    Args:
        kind: "customer" (factures de vente) ou "vendor" (factures d'achat).
        state: "posted" (validées), "draft" (brouillons) ou "all".
        unpaid_only: True pour ne garder que les non/partiellement payées.
        limit: max de factures (défaut 50).
    """
    move_type = "out_invoice" if kind == "customer" else "in_invoice"
    domain: list = [("move_type", "=", move_type)]
    if state != "all":
        domain.append(("state", "=", state))
    if unpaid_only:
        domain.append(("payment_state", "in", ["not_paid", "partial"]))
    try:
        rows = odoo.search_read("account.move", domain, _MOVE_FIELDS, limit, order="invoice_date desc")
        return _fmt(rows) if rows else "Aucune facture pour ces critères."
    except OdooError as exc:
        return f"❌ {exc}"


@mcp.tool()
def overdue_receivables(limit: int = 100) -> str:
    """Factures CLIENTS en retard de paiement (échéance dépassée, non soldées).

    À utiliser pour les relances et le suivi de trésorerie ("qui me doit de l'argent ?").

    Args:
        limit: max de factures (défaut 100).
    """
    domain = [
        ("move_type", "=", "out_invoice"),
        ("state", "=", "posted"),
        ("payment_state", "in", ["not_paid", "partial"]),
        ("invoice_date_due", "<", _today()),
    ]
    try:
        rows = odoo.search_read("account.move", domain, _MOVE_FIELDS, limit, order="invoice_date_due asc")
        if not rows:
            return "✅ Aucune facture client en retard."
        total = sum(r.get("amount_residual", 0) for r in rows)
        return f"⚠️ {len(rows)} facture(s) en retard, total dû ≈ {total:.2f}\n\n" + _fmt(rows)
    except OdooError as exc:
        return f"❌ {exc}"


@mcp.tool()
def treasury_summary() -> str:
    """Résumé de trésorerie : total à recevoir (clients) vs à payer (fournisseurs).

    À utiliser pour une vue d'ensemble rapide de la situation financière.
    """
    try:
        ar = odoo.search_read(
            "account.move",
            [("move_type", "=", "out_invoice"), ("state", "=", "posted"),
             ("payment_state", "in", ["not_paid", "partial"])],
            ["amount_residual"], limit=0,
        )
        ap = odoo.search_read(
            "account.move",
            [("move_type", "=", "in_invoice"), ("state", "=", "posted"),
             ("payment_state", "in", ["not_paid", "partial"])],
            ["amount_residual"], limit=0,
        )
        recevoir = sum(r.get("amount_residual", 0) for r in ar)
        payer = sum(r.get("amount_residual", 0) for r in ap)
        return _fmt({
            "a_recevoir_clients": round(recevoir, 2),
            "nb_factures_clients_ouvertes": len(ar),
            "a_payer_fournisseurs": round(payer, 2),
            "nb_factures_fournisseurs_ouvertes": len(ap),
            "position_nette": round(recevoir - payer, 2),
        })
    except OdooError as exc:
        return f"❌ {exc}"


# ─────────────────────────── Écriture (cadrée) ───────────────────────────


@mcp.tool()
def create_customer_invoice_draft(partner_id: int, lines: list[dict], invoice_date: str | None = None) -> str:
    """Crée une facture CLIENT en BROUILLON (jamais validée — validation humaine dans Odoo).

    À utiliser quand l'utilisateur demande de préparer une facture. Résous d'abord
    le client avec find_partner pour obtenir partner_id.

    Args:
        partner_id: id du client (res.partner).
        lines: lignes de facture, chacune {"label": str, "qty": float, "price": float}.
        invoice_date: date AAAA-MM-JJ (défaut: aujourd'hui).
    """
    values = {
        "move_type": "out_invoice",
        "partner_id": partner_id,
        "invoice_date": invoice_date or _today(),
        "invoice_line_ids": [
            (0, 0, {"name": ln["label"], "quantity": ln.get("qty", 1), "price_unit": ln["price"]})
            for ln in lines
        ],
    }
    guard = _write_guard("account.move", values)
    if guard:
        return guard
    try:
        rec_id = odoo.create("account.move", values)
        return f"✅ Brouillon de facture client créé (id {rec_id}). À vérifier et valider dans Odoo." + _link("account.move", rec_id)
    except OdooError as exc:
        return f"❌ {exc}"


@mcp.tool()
def odoo_create(model: str, values: dict) -> str:
    """Crée un enregistrement générique (création, jamais validation/posting).

    Réservé aux modèles de la liste blanche. Pour les factures,
    préfère create_customer_invoice_draft.

    Args:
        model: modèle technique, ex. "crm.lead", "project.task".
        values: dict des champs → valeurs.
    """
    guard = _write_guard(model, values)
    if guard:
        return guard
    try:
        rec_id = odoo.create(model, values)
        return f"✅ {model} créé (id {rec_id})." + _link(model, rec_id)
    except OdooError as exc:
        return f"❌ {exc}"


@mcp.tool()
def odoo_update(model: str, ids: list[int], values: dict) -> str:
    """Met à jour des champs d'enregistrements existants (jamais validation/posting).

    Réservé aux modèles de la liste blanche. Refuse tout changement d'état.

    Args:
        model: modèle technique.
        ids: liste d'ids à modifier.
        values: dict des champs → nouvelles valeurs.
    """
    guard = _write_guard(model, values)
    if guard:
        return guard
    try:
        odoo.write(model, ids, values)
        return f"✅ {model} {ids} mis à jour."
    except OdooError as exc:
        return f"❌ {exc}"
