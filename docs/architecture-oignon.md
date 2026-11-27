# Suite de gestion PME auto-hébergée : architecture en oignon

Analyse du 2026-11-20. État au 2026-11-21 : les anneaux 0, 1 et 5 et le plan opérateur (Traefik) existent dans le dépôt, et une première instance tourne, voir le [README](../README.md) et [Créer une instance](creer-une-instance.md). Le reste est à l'état d'analyse.

## Objectif

Offrir à une petite PME (Québec ou ailleurs) une suite de gestion d'entreprise clé en main, auto-hébergée et open source, avec la possibilité d'ajouter l'IA par-dessus la suite complète.

Point de départ : Odoo + Hermes, complétés par une couche collaboration, une vitrine web, de l'automatisation et un outillage d'exploitation.

## Hypothèse sur Hermes

Hermes = [Hermes Agent de Nous Research](https://hermes-agent.nousresearch.com/docs/user-guide/features/overview), un agent IA et non une GED. Il va donc dans l'anneau extérieur, pas à côté d'Odoo.

Capacités confirmées dans sa documentation : mémoire persistante, skills, tâches planifiées (cron), sous-agents, passerelles de messagerie, intégration MCP avec filtrage d'outils par serveur, API compatible OpenAI (utilisable derrière Open WebUI, LibreChat, etc.), exécution terminal.

Licence : MIT, selon le [dépôt GitHub](https://github.com/NousResearch/hermes-agent/blob/main/LICENSE).

## L'oignon

C'est un oignon de dépendances, pas de zones réseau : chaque anneau ne connaît que ceux qui sont plus au centre.

```mermaid
flowchart TB
  subgraph A5["5 · Agents IA"]
    subgraph A4["4 · Automatisation"]
      subgraph A3["3 · Vitrine web"]
        subgraph A2["2 · Espace de travail"]
          subgraph A1["1 · Cœur métier"]
            A0["0 · Données + identité"]
          end
        end
      end
    end
  end
  GW["Passerelle modèles + GPU<br/>mutualisé entre clients"]
  OP["Plan opérateur<br/>traverse tous les anneaux"]
  A5 --- GW
  OP -.- A5
```

Tout est isolé par client, sauf la passerelle de modèles et le GPU, mutualisés.

| Anneau | Contenu | Rôle | Forfait |
|---|---|---|---|
| 0 · Données + identité | PostgreSQL, stockage de fichiers, Authentik (SSO, 2FA) | Seule partie irremplaçable ; cible des sauvegardes | inclus partout |
| 1 · Cœur métier | Odoo Community (CRM, ventes, facturation, inventaire) | Source de vérité d'affaires | Essentiel |
| 2 · Espace de travail | Nextcloud + Collabora ou OnlyOffice | Fichiers et documents partagés | Collaboration |
| 3 · Vitrine web | Odoo Website (ou WordPress), portail client, Chatwoot, Umami | Seule surface publique | Présence |
| 4 · Automatisation | Moteur de workflows (n8n ou équivalent) | Flux déterministes et auditables | Automatisé |
| 5 · Agents IA | Hermes par client, index RAG, interface de chat ; LiteLLM + vLLM mutualisés | Jugement et langage naturel | IA |
| Plan opérateur | Coolify, Traefik, Restic, Uptime Kuma, WireGuard | Outillage de l'opérateur, invisible pour le client | — |

## Les règles qui en font un oignon

1. **Dépendances vers le centre seulement.** Odoo ignore que l'IA existe. Le test : arrêter un anneau extérieur ne casse rien à l'intérieur. C'est ce qui rend l'IA réellement optionnelle et chaque anneau vendable comme forfait.
2. **Événements vers l'extérieur.** Un anneau interne émet un webhook (« facture reçue ») sans savoir qui écoute ; l'automatisation ou l'agent s'y abonne.
3. **La vérité vit au centre.** L'anneau 5 ne contient que du dérivé (embeddings, mémoire d'agent), donc reconstruisible. Une demande d'effacement Loi 25 se traite au centre, puis on réindexe.
4. **L'IA écrit en brouillon, par API.** Hermes se branche sur Odoo et Nextcloud par MCP avec un compte de service restreint, jamais en SQL direct. Son exécution terminal doit être désactivée ou isolée chez chaque client.
5. **Déterministe en 4, jugement en 5.** Hermes a son propre cron et ses skills, ce qui recoupe n8n. L'agent appelle un workflow comme un outil ; un flux comptable ne dépend jamais d'un LLM.

## Risques et corrections par rapport à la pile initiale

- **Hermes remplace une partie de la pile IA proposée.** Dify et AnythingLLM deviennent redondants.
- **n8n n'est pas open source.** Selon [leur guide de licence](https://support.n8n.io/article/can-i-use-your-license-for-my-use-case), bâtir et opérer des workflows pour des clients est permis tant qu'ils n'ont aucun accès à l'éditeur. Une licence commerciale est requise si n8n est hébergé comme service ou si le client configure ses workflows, y compris via un agent IA agissant pour lui. Alternatives à évaluer : Windmill, Activepieces, Node-RED (licences non vérifiées).
- **Open WebUI interdit la marque blanche.** Depuis la v0.6.6, [sa licence](https://docs.openwebui.com/license) interdit le rebranding et même une mention « Géré par X » au-delà de 50 utilisateurs. Le seuil est décrit comme agrégé ; à confirmer s'il s'additionne entre clients.
- **Comptabilité : Odoo Community n'est pas à parité avec QuickBooks Online Canada.** Vérifié le 2026-11-21 sur une base Odoo 19 Community avec `l10n_ca` et sur les branches 19.0 d'OCA. À parité : plan comptable canadien, taxes TPS/TVH/TVQ/TVP, positions fiscales par province, verrouillage et piste d'audit. Absent de Community : états financiers (bilan, résultats), écran de déclaration TPS/TVQ, rapprochement bancaire, flux bancaires, import de relevés, OCR. OCA 19.0 ajoute grand livre, balance, comptes âgés (`account_financial_report`), un rapprochement en bêta (`account_reconcile_oca`) et l'import CAMT/CSV/QIF, mais ni OFX ni flux bancaires, et [OCA/l10n-canada](https://github.com/OCA/l10n-canada) est vide. La paie québécoise (T4, RL-1, relevé d'emploi) n'existe ni en Community ni dans la [paie Enterprise](https://www.odoo.com/documentation/19.0/applications/hr/payroll/payroll_localizations.html). Ne pas promettre « toute la gestion » : la paie, la T2/CO-17 et les déclarations restent chez le comptable ou dans un outil externe.
- **Odoo 19 plutôt que 20.** Au 2026-11-21, la branche 20.0 d'[OCA/account-reconcile](https://github.com/OCA/account-reconcile) ne contient aucun module, contre quatre en 19.0. Le dépôt épingle donc Odoo 19.0, qui a déjà l'API JSON-2.
- **Le serveur MCP d'Odoo n'est pas dans Community.** Odoo 20 [documente un serveur MCP intégré](https://www.odoo.com/documentation/20.0/applications/productivity/ai/mcp_server.html), mais le dossier `addons` de la branche 20.0 d'odoo/odoo ne contient aucun module `ai` ou `mcp`. Le dépôt embarque donc son propre serveur MCP (`anneaux/5-agents/mcp-odoo/`), au-dessus de l'API JSON-2.
- **« L'IA écrit en brouillon » tient à deux verrous.** Un serveur MCP générique ([mcp-server-odoo](https://github.com/ivnvxd/mcp-server-odoo), essayé d'abord) laissait le compte de service passer un devis à l'état confirmé par une simple écriture du champ `state`. Le serveur maison n'écrit que sur une liste blanche de modèles, n'expose aucune action de validation et refuse toute écriture de `state` ; les groupes Odoo du compte de service bornent le reste. Limite connue : un champ autre que `state` qui piloterait un flux n'est pas couvert.
- **Courriel auto-hébergé.** À laisser hors de l'oignon au départ : c'est le risque de support le plus élevé (délivrabilité), et la PME a déjà un courriel qui fonctionne.
- **Trop de services pour un premier client.** Une dizaine de services par PME, c'est lourd à opérer seul.

## Première tranche vendable

Anneaux 0 + 1, Odoo Website comme vitrine, et Hermes branché sur Odoo par MCP. Nextcloud, Chatwoot et l'automatisation s'ajoutent ensuite sans toucher au centre.

## Questions ouvertes

- Moteur de workflows : n8n réservé à l'opérateur, ou un moteur sous licence OSI ?
- Interface de chat : la webapp de Hermes sert pour l'instant ; un frontal à la marque de l'opérateur reste à décider (Open WebUI interdit la marque blanche).
- Inférence : API externe sans rétention au départ, ou GPU dédié dès le premier client ?
- Comptabilité : Odoo Community + OCA suffit-il pour une PME québécoise ?

## Prochaines étapes

1. Alertes : échec des sauvegardes et des restaurations de contrôle, pannes de services et certificats ; canal ntfy ou courriel à choisir.
2. Mises à jour des images épinglées, avec sauvegarde et retour arrière.
3. Dépôt Git distant et clone sur l'hôte à la place de la copie rsync.
4. Comptabilité : évaluer les modules OCA 19.0 (rapports, rapprochement, import de relevés) avec un comptable.
5. Site web d'estran : installer `website` et les couleurs de l'entreprise.
6. Agents : autoriser l'écriture des brouillons par `AGENT_ODOO_MODELES_ECRITURE` une fois les droits Odoo choisis.
7. Ajouter les anneaux 2 à 4, une fois le moteur de workflows choisi (licence n8n).

Fait : sauvegarde Restic de l'anneau 0, des volumes d'Odoo et des secrets de chaque client, avec un test de restauration hebdomadaire ([Créer une instance, étape 6](creer-une-instance.md#6-sauvegarder)). Authentik exige TOTP ou WebAuthn ; « Agents » est réservé à son groupe ou aux administrateurs. La délégation « Gestion des comptes » est prête, mais aucun membre n'est désigné sur estran ; `akadmin` doit encore inscrire son second facteur et des codes de secours. La connexion locale de secours d'Odoo exige désormais aussi TOTP.
