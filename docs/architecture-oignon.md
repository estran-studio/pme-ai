# Suite de gestion PME auto-hébergée : architecture en oignon

Analyse du 2026-11-20. État : exploration, rien n'est déployé ni testé.

## Objectif

Offrir à une petite PME (Québec ou ailleurs) une suite de gestion d'entreprise clé en main, auto-hébergée et open source, avec la possibilité d'ajouter l'IA par-dessus la suite complète.

Point de départ : Odoo + Hermes, complétés par une couche collaboration, une vitrine web, de l'automatisation et un outillage d'exploitation.

## Hypothèse sur Hermes

Hermes = [Hermes Agent de Nous Research](https://hermes-agent.nousresearch.com/docs/user-guide/features/overview), un agent IA et non une GED. Il va donc dans l'anneau extérieur, pas à côté d'Odoo.

Capacités confirmées dans sa documentation : mémoire persistante, skills, tâches planifiées (cron), sous-agents, passerelles de messagerie, intégration MCP avec filtrage d'outils par serveur, API compatible OpenAI (utilisable derrière Open WebUI, LibreChat, etc.), exécution terminal.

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
- **Comptabilité Odoo Community.** Non vérifié : le rapprochement bancaire et les rapports financiers complets seraient en Enterprise et demanderaient des modules OCA en Community. À valider avec un comptable québécois (TPS/TVQ, paie) avant de promettre « toute la gestion ».
- **Courriel auto-hébergé.** À laisser hors de l'oignon au départ : c'est le risque de support le plus élevé (délivrabilité), et la PME a déjà un courriel qui fonctionne.
- **Trop de services pour un premier client.** Une dizaine de services par PME, c'est lourd à opérer seul.

## Première tranche vendable

Anneaux 0 + 1, Odoo Website comme vitrine, et Hermes branché sur Odoo par MCP. Nextcloud, Chatwoot et l'automatisation s'ajoutent ensuite sans toucher au centre.

## Questions ouvertes

- Moteur de workflows : n8n réservé à l'opérateur, ou un moteur sous licence OSI ?
- Interface de chat : Open WebUI avec sa marque, ou un autre frontal devant l'API de Hermes ?
- Inférence : API externe sans rétention au départ, ou GPU dédié dès le premier client ?
- Comptabilité : Odoo Community + OCA suffit-il pour une PME québécoise ?
- Licence de Hermes Agent : à confirmer avant usage commercial.

## Prochaine étape proposée

Poser le squelette du dépôt avec un fichier Compose par anneau, pour que la règle 1 soit vérifiable en arrêtant un anneau à la fois.
