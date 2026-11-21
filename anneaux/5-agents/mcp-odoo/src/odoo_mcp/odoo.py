"""Client Odoo minimal sur l'API JSON-2 (Odoo 19+).

Une seule dépendance : requests. L'identité est celle de la clé d'API : Odoo
applique les droits de son utilisateur à chaque appel.

Doc : https://www.odoo.com/documentation/19.0/developer/reference/external_api.html
"""

from __future__ import annotations

import os
import pathlib

import requests


class OdooError(RuntimeError):
    """Erreur côté Odoo (auth, droits, domaine invalide, etc.)."""


class Odoo:
    def __init__(self, timeout: int = 30) -> None:
        self.url = os.environ["ODOO_URL"].rstrip("/")
        self.timeout = timeout
        self.session = requests.Session()
        self.session.headers.update({
            "Authorization": "Bearer " + pathlib.Path(os.environ["ODOO_API_KEY_FILE"]).read_text().strip(),
            "X-Odoo-Database": os.environ["ODOO_DB"],
        })

    def call(self, model: str, method: str, **params):
        try:
            resp = self.session.post(f"{self.url}/json/2/{model}/{method}", json=params, timeout=self.timeout)
        except requests.RequestException as exc:
            raise OdooError(f"Odoo injoignable ({self.url}) : {exc}") from exc
        if not resp.ok:
            try:
                msg = resp.json()["message"]
            except (ValueError, KeyError):
                msg = f"HTTP {resp.status_code}"
            raise OdooError(msg)
        return resp.json()

    # --- raccourcis lecture ---

    def search_read(self, model, domain=None, fields=None, limit=80, order=None):
        params = {"domain": domain or [], "fields": fields or []}
        if limit:
            params["limit"] = limit
        if order:
            params["order"] = order
        return self.call(model, "search_read", **params)

    def search_count(self, model, domain=None) -> int:
        return self.call(model, "search_count", domain=domain or [])

    def fields_get(self, model, attributes=("string", "type", "required", "help", "relation")):
        return self.call(model, "fields_get", attributes=list(attributes))

    # --- raccourcis écriture (cadrés par le serveur, voir server.py) ---

    def create(self, model, values: dict) -> int:
        return self.call(model, "create", vals_list=[values])[0]

    def write(self, model, ids: list[int], values: dict) -> bool:
        return self.call(model, "write", ids=ids, vals=values)
