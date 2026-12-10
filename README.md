# SAÉ 5.02 — Déploiement automatisé d’une plateforme de supervision réseau

**BUT 3 Réseaux & Télécommunications — IUT de Roanne**  
**Projet individuel — Llascer SIMBA**

> **État du projet au 10 décembre 2026 :** la supervision HTTP et les alertes ont été déployées et testées ; Grafana dispose d'un tableau de bord provisionné par Ansible. La supervision système avec Node Exporter, le lancement global par `site.yml` et certains tests de reproductibilité restent à finaliser. Ce dépôt documente les éléments effectivement exécutés, sans présenter les travaux prévus comme réalisés.

## 1. Contexte, besoin et problématique

Une infrastructure peut être accessible en réseau tout en hébergeant un service web indisponible. Vérifier manuellement chaque site ne permet pas de détecter rapidement les pannes ni de conserver leur historique.

**Problématique :** comment déployer de façon reproductible une plateforme capable de surveiller plusieurs services HTTP, de détecter leurs indisponibilités et de présenter des alertes et des indicateurs de disponibilité, en limitant les interventions manuelles ?

Le projet utilise **Ansible** pour automatiser la configuration et le déploiement, **Docker Compose** pour exécuter les applications, et **Prometheus / Blackbox Exporter / Alertmanager / Grafana** pour la supervision.

Le sujet se distingue d'un déploiement web classique : l'objectif principal est **la supervision et l'observabilité des services**, pas seulement leur hébergement.

## 2. Périmètre et état d'avancement

| Fonction | État au 10/12/2026 | Preuve / remarque |
|---|---|---|
| Deux VM Ubuntu et communication SSH | Réalisé | Connexion SSH et `ansible -m ping` vérifiées sur les deux hôtes |
| Installation de Docker et Docker Compose par Ansible | Réalisé | Exécution du playbook `03_docker.yml` sur les deux VM |
| Deux conteneurs Nginx distincts | Réalisé | `docker ps`, accès HTTP sur 8081 et 8082 |
| Prometheus | Réalisé | Interface :9090 et requête PromQL `up` |
| Blackbox Exporter | Réalisé | Sondes HTTP 8081/8082 : `probe_success = 1` |
| Détection d'une panne HTTP | Testé | Arrêt de `sae-nginx1` → `probe_success = 0` |
| Alertmanager | Réalisé et testé | Alerte `NginxIndisponible` visible sur :9093 |
| Grafana | Réalisé | Connexion à Prometheus, dashboard provisionné :3000 |
| Ansible Vault | Réalisé | Mot de passe administrateur Grafana dans `vault.yml` chiffré |
| Idempotence du rôle Nginx | Vérifiée | Deuxième exécution : `changed=0` |
| Idempotence de tous les rôles | À valider | Secondes exécutions et mises à jour ciblées à documenter |
| Node Exporter (CPU, RAM, disque) | À faire | Rôle et collecte des métriques système |
| Commande de déploiement global `site.yml` | À compléter | Les playbooks sont pour l'instant lancés individuellement |
| Notifications e-mail / messagerie | Non réalisées | Les alertes sont consultables dans Alertmanager ; aucun canal externe configuré |
| Durcissement réseau, HTTPS, healthchecks Docker | Améliorations possibles | Non démontrés à ce stade |

Aucune fonctionnalité non testée n'est considérée comme validée dans ce document.

## 3. Architecture technique

### Machines virtuelles et réseau

L'environnement est exécuté sous **VirtualBox** après l'indisponibilité des droits nécessaires sur l'infrastructure vSphere initialement envisagée.

| VM | Système | Ressources attribuées | IP privée (Host-Only) | Fonction |
|---|---|---|---|---|
| `SAE-MANAGER` / `sae-manager` | Ubuntu Server 24.04 LTS minimal | 2 vCPU, 3 Go RAM, 30 Go disque | `192.168.56.102` | Contrôleur Ansible et supervision |
| `SAE-SRV1` / `sae-srv1` | Ubuntu Desktop 26.04 LTS | 2 vCPU, 4 Go RAM, 30 Go disque | `192.168.56.104` | Hébergement des deux sites web |

Chaque VM utilise **deux interfaces** :
- `enp0s3` en **NAT** pour l'accès Internet (adresse typique `10.0.2.15` sur chaque VM, NAT séparé) ;
- `enp0s8` en **Host-Only** (`192.168.56.0/24`) pour les échanges entre VM et avec le PC Windows (`192.168.56.101`).

**Attention :** les IP `192.168.56.102` et `.104` ont été attribuées par DHCP, elles ne sont pas encore garanties statiques. Si elles changent, l'inventaire Ansible et les cibles de supervision doivent être adaptés.

### Conteneurs, services, ports, volumes

| Machine | Service | Mode | Version constatée / configurée | Port publié | Persistance |
|---|---|---|---|---|---|
| MANAGER | Prometheus | Docker | `prom/prometheus:v3.4.2` | `9090` | volume Docker `prometheus_data` |
| MANAGER | Blackbox Exporter | Docker | `prom/blackbox-exporter:v0.27.0` | `9115` | configuration montée en lecture seule |
| MANAGER | Alertmanager | Docker | `prom/alertmanager:v0.28.1` | `9093` | volume Docker `alertmanager_data` |
| MANAGER | Grafana | Docker | `grafana/grafana:12.1.1` | `3000` | volume Docker `grafana_data` |
| SRV1 | `sae-nginx1` | Docker | `nginx:1.28-alpine` | `8081` → `80` | site de démonstration |
| SRV1 | `sae-nginx2` | Docker | `nginx:1.28-alpine` | `8082` → `80` | site de démonstration |
| SRV1 | Node Exporter | Prévu sur l'hôte | Non déployé | `9100` prévu | sans objet |

Les ports ont été publiés sur les interfaces des VM pendant le développement. **Ils ne constituent pas une configuration de production sécurisée** : un filtrage et une restriction des accès restent à mettre en place si l'environnement est exposé au-delà du réseau de laboratoire.

### Dépendances et flux

```text
PC Windows (192.168.56.101)
    ├── SSH (22) ───────────────> SAE-MANAGER / SAE-SRV1
    ├── HTTP (3000) ────────────> Grafana
    ├── HTTP (9090) ────────────> Prometheus
    ├── HTTP (9093) ────────────> Alertmanager
    └── HTTP (8081 / 8082) ────> Nginx 1 / Nginx 2

SAE-MANAGER (192.168.56.102)
    ├── Ansible ─────── SSH ───> SAE-SRV1 (192.168.56.104)
    ├── Prometheus ─── :9115 ──> Blackbox Exporter
    │                                ├── HTTP :8081 ──> Nginx 1
    │                                └── HTTP :8082 ──> Nginx 2
    ├── Prometheus ─── :9093 ──> Alertmanager (alertes)
    └── Grafana ────── :9090 ──> Prometheus (requêtes)
```

**Fonctionnement :** Blackbox Exporter réalise les tests HTTP à la demande de Prometheus ; Prometheus collecte les métriques toutes les 15 secondes, évalue les règles d'alerte et transmet celles qui se déclenchent à Alertmanager. Grafana interroge Prometheus pour afficher les résultats. Si Blackbox devient inaccessible, Prometheus ne récupère plus les sondes ; il faut distinguer une cible HTTP en panne d'un échec de collecte.

## 4. Organisation du dépôt

```text
README.md
ansible/
├── inventory.ini
├── site.yml                      # squelette à compléter
├── group_vars/
│   └── manager/
│       └── vault.yml            # chiffré avec Ansible Vault
├── playbooks/
│   ├── 01_preparation.yml
│   ├── 02_exporters.yml         # ancien playbook à adapter
│   ├── 03_docker.yml
│   ├── 04_nginx.yml
│   ├── 05_prometheus.yml
│   ├── 06_blackbox.yml
│   ├── 07_alertmanager.yml
│   └── 08_grafana.yml
└── roles/
    ├── docker/tasks/main.yml
    ├── nginx/{tasks,files}/
    ├── prometheus/{tasks,files}/
    ├── blackbox_exporter/{tasks,files}/
    ├── alertmanager/{tasks,files}/
    └── grafana/
        ├── tasks/main.yml
        ├── templates/grafana.env.j2
        └── files/
            ├── datasource.yml
            ├── dashboards.yml
            ├── compose.yml
            └── dashboards/supervision-nginx.json
```

`ansible/playbooks/02_exporters.yml` date d'une première architecture et prévoyait également une installation de Nginx par paquets. **Ne pas l'exécuter tel quel** sur l'architecture actuelle sans le revoir : les sites Nginx sont maintenant déployés dans Docker.

### Rôle des playbooks et des variables

- `01_preparation.yml` : actualisation de la liste des paquets et installation des outils de base.
- `03_docker.yml` : installation de Docker/Compose et activation du service Docker.
- `04_nginx.yml` : création des fichiers nécessaires et démarrage des deux conteneurs Nginx sur SRV1.
- `05_prometheus.yml` : configuration des sondes, règles d'alerte et démarrage de Prometheus.
- `06_blackbox.yml` : module HTTP `http_2xx` et déploiement de Blackbox Exporter.
- `07_alertmanager.yml` : configuration des groupes d'alertes et démarrage d'Alertmanager.
- `08_grafana.yml` : configuration de la source Prometheus, secret généré depuis Vault et dashboard Nginx provisionné.

L'**inventaire** associe les noms logiques `sae-manager` / `sae-srv1` aux IP des VM. Les fichiers `compose.yml`, `prometheus.yml`, `blackbox.yml`, `alertes.yml`, `datasource.yml` et le JSON Grafana portent les paramètres techniques. À ce stade, **plusieurs IP et ports sont écrits directement dans les fichiers**, et non centralisés en variables Ansible : la paramétrisation reste une amélioration à réaliser.

La variable sensible `vault_grafana_admin_password`, placée dans `ansible/group_vars/manager/vault.yml`, est chiffrée. Le rôle Grafana la réinjecte à l'exécution dans `/opt/sae502/grafana/grafana.env` avec le mode `0600` et `no_log: true`. Le mot de passe n'est donc pas en clair dans le dépôt, mais le fichier généré sur la VM doit rester protégé.

## 5. Prérequis et lancement

### Prérequis

- Deux VM Ubuntu démarrées, cartes NAT + Host-Only fonctionnelles ;
- accès SSH avec l'utilisateur `saeadmin` ;
- clé SSH du contrôleur Ansible autorisée sur SRV1 ;
- Ansible installé sur `SAE-MANAGER`, ainsi que Git ;
- Docker téléchargé/installé par le playbook dédié ;
- fichier Vault existant et mot de passe Vault connu du responsable du projet.

Le dépôt peut être cloné avec la clé GitHub SSH autorisée :

```bash
git clone git@github.com:Llascer/SAE5.02-Supervision-Reseau.git
cd SAE5.02-Supervision-Reseau
```

### Contrôle de connectivité et de syntaxe

```bash
ansible -i ansible/inventory.ini all -m ping
ansible-playbook -i ansible/inventory.ini ansible/playbooks/04_nginx.yml --syntax-check
```

### Déploiement manuel documenté, dans l'ordre

**Les playbooks sont pour l'instant exécutés séparément ; `site.yml` n'est pas encore une commande de déploiement global valide.** Le prérequis `--ask-become-pass` demande le mot de passe `sudo` de l'hôte ciblé. Si les deux VM ont des mots de passe différents, lancer les playbooks concernés séparément avec `--limit`.

**1 — Préparation de SRV1 (exemple)**

```bash
ansible-playbook -i ansible/inventory.ini ansible/playbooks/01_preparation.yml --limit sae-srv1 --ask-become-pass
```

**2 — Docker sur les deux VM (individuellement si besoin)**

```bash
ansible-playbook -i ansible/inventory.ini ansible/playbooks/03_docker.yml --limit sae-srv1 --ask-become-pass
ansible-playbook -i ansible/inventory.ini ansible/playbooks/03_docker.yml --limit sae-manager --ask-become-pass
```

**3 — Services Nginx, puis supervision**

```bash
ansible-playbook -i ansible/inventory.ini ansible/playbooks/04_nginx.yml --ask-become-pass
ansible-playbook -i ansible/inventory.ini ansible/playbooks/06_blackbox.yml --ask-become-pass
ansible-playbook -i ansible/inventory.ini ansible/playbooks/07_alertmanager.yml --ask-become-pass
ansible-playbook -i ansible/inventory.ini ansible/playbooks/05_prometheus.yml --ask-become-pass
ansible-playbook -i ansible/inventory.ini ansible/playbooks/08_grafana.yml --ask-become-pass --ask-vault-pass
```

L'ordre retenu installe d'abord les services à sonder, puis les composants de collecte et d'alerte, enfin Grafana. Une fois les services présents, les playbooks peuvent être rejoués pour appliquer une mise à jour.

**Remarque de reproductibilité :** le premier déploiement dépend aussi du réseau, du téléchargement des images Docker et de la disponibilité de Docker Hub. Un essai complet depuis deux VM propres reste à effectuer.

## 6. Vérifications fonctionnelles et scénario de démonstration

### Vérifier les conteneurs et les interfaces

Sur `SAE-MANAGER` :

```bash
sudo docker ps
curl -s 'http://localhost:9090/api/v1/query?query=up'
curl -s 'http://localhost:9090/api/v1/query?query=probe_success'
```

Depuis le PC Windows (Host-Only) :

| Interface | URL |
|---|---|
| Nginx 1 | http://192.168.56.104:8081 |
| Nginx 2 | http://192.168.56.104:8082 |
| Prometheus | http://192.168.56.102:9090 |
| Alertmanager | http://192.168.56.102:9093 |
| Grafana | http://192.168.56.102:3000 |

Dans Prometheus ou Grafana :

```promql
probe_success
```

**Résultat attendu :** valeur `1` pour chaque site joignable, `0` pour une sonde HTTP échouée. L'absence de série (« No data ») ne prouve pas une panne du site : cela peut indiquer un problème de collecte ou de connexion.

### Démonstration : panne Nginx 1 et alerte

1. Montrer les deux valeurs `probe_success = 1` dans Prometheus ou Grafana.
2. Arrêter **uniquement** le premier conteneur depuis Ansible :

   ```bash
   ansible -i ansible/inventory.ini sae-srv1 -b -K -m command -a 'docker stop sae-nginx1'
   ```

3. Observer `probe_success = 0` pour le port `8081`, mais `1` pour `8082`.
4. La règle `NginxIndisponible` passe de *inactive* à *pending*, puis *firing* après **30 secondes de condition continue** (plus la collecte et l'évaluation, configurées à 15 secondes). Vérifier l'alerte sur l'interface d'Alertmanager.
5. Relancer le service :

   ```bash
   ansible -i ansible/inventory.ini sae-srv1 -b -K -m command -a 'docker start sae-nginx1'
   ```

6. Vérifier le retour à `probe_success = 1` puis la résolution de l'alerte.

**Important :** les commandes `docker stop/start` sont ici des actions de **test de panne**, pas le mécanisme de réparation automatisée. Aucune auto-remédiation n'a été démontrée.

### Idempotence

Le rôle Nginx a été exécuté deux fois : la deuxième exécution a affiché `changed=0`.

```bash
ansible-playbook -i ansible/inventory.ini ansible/playbooks/04_nginx.yml --ask-become-pass
```

Pour la soutenance, montrer un `PLAY RECAP` et expliquer : `ok` = tâches réussies, `changed` = modifications appliquées, `failed` = erreurs. Les autres rôles doivent encore être rejoués et contrôlés. Les tâches Docker Compose utilisent actuellement une commande `docker compose up -d` avec détection de changement basée sur sa sortie ; cette approche fonctionne dans les essais réalisés, mais mériterait d'être renforcée pour une idempotence robuste.

## 7. Sécurité, persistance et limites

**Déjà mis en place :** accès SSH, secret Grafana chiffré dans Ansible Vault, fichier généré avec permissions `0600`, `no_log: true`, configurations montées en lecture seule et volumes persistants pour Prometheus, Alertmanager et Grafana. Les versions des images Docker sont fixées à des tags précis.

**Limites actuelles :**

- IP privées attribuées par DHCP ; risque de changement après redémarrage ;
- deux VM partageant une seule machine physique : l'environnement n'est pas tolérant aux pannes matérielles ;
- accès HTTP non chiffré aux interfaces sur le réseau de laboratoire ;
- ports exposés sur toutes les interfaces de la VM, sans filtrage documenté ;
- pas de notifications externes : les alertes sont visibles dans Alertmanager seulement ;
- pas encore de supervision CPU/RAM/disque avec Node Exporter ;
- pas encore de procédure automatisée de sauvegarde/restauration démontrée ;
- absence de déploiement complet depuis des VM vierges avec une seule commande.

### Incidents rencontrés et solutions

| Incident | Diagnostic / solution appliquée |
|---|---|
| Ansible `Timeout waiting for privilege escalation prompt` sur SRV1 | `sudo-rs` de l'Ubuntu 26.04 a été remplacé par le `sudo` classique à l'aide des alternatives |
| Erreur de chemin d'un rôle Ansible | Chemin du rôle corrigé relativement au playbook |
| `prometheus.yml` introuvable | Fichier créé sous un nom erroné (`prometheus.yml*`) puis renommé |
| Téléchargements Docker interrompus / DNS temporairement indisponible | Diagnostic DNS puis téléchargement séparé des images (`docker pull`), avant nouvelle exécution Ansible |
| `no_log` masque une erreur Grafana | Vérification du Vault, de la présence de la variable et nouveau lancement du playbook |
| VM ralentie : `soft lockup`, charge élevée, « No data » | Conteneurs et ressources contrôlés ; incident transitoire, cause racine non confirmée |
| Disparition de `enp0s8` et perte de SSH | Vérification de l'adaptateur Host-Only et redémarrage de la VM ; connectivité rétablie |

## 8. Travaux restants et axes d'amélioration

1. Ajouter un rôle **Node Exporter** et un job Prometheus pour les métriques CPU, RAM et disque de SRV1.
2. Compléter `ansible/site.yml` pour piloter le déploiement dans un ordre défini depuis une commande principale ; ajouter les vérifications et, si nécessaire, des tags.
3. Rejouer chaque rôle, relever les valeurs `changed`, puis vérifier une mise à jour ciblée.
4. Paramétrer les IP, ports et tags d'images dans des variables Ansible dédiées, au lieu de les disperser dans les fichiers.
5. Prévoir des IP stables (réservations DHCP ou configuration statique adaptée au réseau Host-Only).
6. Améliorer la sécurité des ports, l'authentification, les contrôles de santé et les sauvegardes ; configurer un récepteur de notification si demandé.
7. Vérifier un déploiement depuis un environnement propre pour démontrer la reproductibilité complète.

## 9. Questions de soutenance : où trouver les réponses ?

| Question du professeur | Élément du dépôt / réponse |
|---|---|
| Quel composant teste les sites ? | `ansible/roles/blackbox_exporter/files/blackbox.yml` : module HTTP 200 |
| Où modifier les cibles Nginx ? | `ansible/roles/prometheus/files/prometheus.yml` : job `blackbox_http` |
| Comment déclencher une alerte ? | `ansible/roles/prometheus/files/alertes.yml` : règle `NginxIndisponible` |
| Où est la configuration d'Alertmanager ? | `ansible/roles/alertmanager/files/alertmanager.yml` |
| Où est la connexion Grafana → Prometheus ? | `ansible/roles/grafana/files/datasource.yml` |
| Où est le dashboard automatisé ? | `ansible/roles/grafana/files/dashboards/supervision-nginx.json` et `dashboards.yml` |
| Quel secret protège Vault ? | `ansible/group_vars/manager/vault.yml` : mot de passe administrateur Grafana |
| Comment déployer Grafana ? | `ansible/playbooks/08_grafana.yml`, rôle Grafana et `--ask-vault-pass` |
| Quel est le point faible actuel ? | IP en DHCP, commandes séparées, tests globaux à compléter |

## 10. Notes de méthode

Les composants ont été ajoutés progressivement, avec vérification de syntaxe (`ansible-playbook --syntax-check`), lancement, contrôle du résultat (`docker ps`, HTTP, PromQL), test de panne et correction des erreurs. Le dépôt Git sert à versionner les playbooks et configurations ; il n'est pas un substitut à la démonstration d'une exécution Ansible réelle.

**Usage de l'IA :** une assistance IA a été utilisée pour aider à structurer la documentation et proposer des configurations. Les commandes effectivement exécutées, les résultats obtenus, les corrections effectuées et les limites sont décrits ci-dessus ; leur maîtrise doit être démontrée individuellement à l'oral.

---

*Dernière mise à jour documentaire : 10 décembre 2026. Vérifier les informations d'environnement et l'état des tâches restantes avant l'évaluation finale.*
