# SAÉ 5.02 — Déploiement automatisé d’une plateforme de supervision réseau

**BUT 3 Réseaux & Télécommunications — IUT de Roanne**  
**Projet individuel — Llascer SIMBA**

> **État au 14 décembre 2026 :** déploiement Ansible opérationnel sur deux VM, supervision HTTP et système fonctionnelle, tableau de bord Grafana provisionné, alerte de panne et réparation de Nginx 1 testées, idempotence globale vérifiée sur l'environnement déjà déployé. Un déploiement intégral depuis deux VM vierges et la sécurisation de type production n'ont pas encore été démontrés.

## 1. Contexte et objectif

Un site peut devenir inaccessible alors que sa machine continue de fonctionner. Des contrôles manuels ne suffisent pas pour détecter rapidement les incidents et comprendre l'état des ressources.

**Problématique :** comment automatiser le déploiement d'une plateforme capable de surveiller la disponibilité de plusieurs sites HTTP, de suivre les ressources d'un serveur Linux et de signaler les incidents ?

La solution associe **Ansible** (automatisation), **Docker Compose** (conteneurs), **Prometheus** (collecte et règles), **Blackbox Exporter** (sondes HTTP), **Node Exporter** (métriques système), **Alertmanager** (gestion des alertes) et **Grafana** (visualisation). Le sujet porte sur la **supervision**, pas sur le simple hébergement d'un site web.

## 2. Périmètre et état d'avancement

| Fonction | État | Validation effectuée |
|---|---|---|
| Deux VM Ubuntu, réseau Host-Only, SSH | Réalisé | Adresses IP et connexion Ansible vérifiées |
| Installation Docker / Docker Compose via Ansible | Réalisé | Playbook `03_docker.yml` exécuté |
| Deux sites Nginx conteneurisés | Réalisé | Accès HTTP sur `8081` et `8082` |
| Prometheus et Blackbox Exporter | Réalisé | Deux sondes `probe_success=1` en état normal |
| Node Exporter sur SAE-SRV1 | Réalisé | Cible `192.168.56.104:9100` **UP**, métriques CPU/RAM/disque |
| Grafana provisionné par Ansible | Réalisé | Deux statuts Nginx + trois graphiques système |
| Règle d'alerte et Alertmanager | Réalisé | Alerte critique `NginxIndisponible` observée |
| Déploiement global via `site.yml` | Réalisé | Une commande, sans échec, sur les deux VM existantes |
| Idempotence globale | Vérifiée sur l'environnement existant | Deuxième exécution : `changed=0` sur les deux VM |
| Simulation de panne et réparation par Ansible | Réalisé | Arrêt Nginx 1 → alerte → redémarrage → disparition de l'alerte |
| Idempotence de la réparation | Vérifiée | Seconde exécution : `changed=0`, `skipped=1` |
| Déploiement intégral depuis des VM vierges | **Non encore validé** | À tester sur un environnement propre |
| Alertes par e-mail ou messagerie | **Non réalisées** | Alertes consultées dans Alertmanager uniquement |
| HTTPS, filtrage, sauvegarde/restauration automatisée | **Non réalisés** | Améliorations de sécurité et d'exploitation |

## 3. Architecture

### Machines virtuelles et réseau

Le projet utilise **VirtualBox**, l'accès à l'infrastructure vSphere initialement envisagée n'étant pas disponible.

| VM | Système | Ressources configurées | IP Host-Only | Rôle |
|---|---|---|---|---|
| **SAE-MANAGER** (`sae-manager`) | Ubuntu Server 24.04 LTS | 2 vCPU, 3 Go RAM | `192.168.56.102` | Contrôleur Ansible et services de supervision |
| **SAE-SRV1** (`sae-srv1`) | Ubuntu Desktop 26.04 LTS | 2 vCPU, 4 Go RAM | `192.168.56.104` | Sites Nginx et Node Exporter |

Chaque VM possède une interface **NAT** (`enp0s3`) pour Internet et une interface **Host-Only** (`enp0s8`, réseau `192.168.56.0/24`) pour communiquer entre elles et avec le PC hôte. **Les IP Host-Only sont actuellement attribuées par DHCP** : elles peuvent changer après un redémarrage.

### Conteneurs et ports

| VM | Conteneur | Image | Port sur la VM | Rôle |
|---|---|---|---|---|
| MANAGER | `sae-prometheus` | `prom/prometheus:v3.4.2` | `9090` | Collecte des métriques et évaluation des règles |
| MANAGER | `sae-blackbox` | `prom/blackbox-exporter:v0.27.0` | `9115` | Vérification HTTP des sites |
| MANAGER | `sae-alertmanager` | `prom/alertmanager:v0.28.1` | `9093` | Réception et consultation des alertes |
| MANAGER | `sae-grafana` | `grafana/grafana:12.1.1` | `3000` | Tableaux de bord |
| SRV1 | `sae-nginx1` | `nginx:1.28-alpine` | `8081` → `80` | Site web n° 1 |
| SRV1 | `sae-nginx2` | `nginx:1.28-alpine` | `8082` → `80` | Site web n° 2 |
| SRV1 | `sae-node-exporter` | `prom/node-exporter:v1.9.1` | `9100` | Métriques système de la VM |

Les configurations applicatives sont copiées ou montées par Docker Compose ; **Prometheus, Grafana et Alertmanager utilisent des volumes de données persistants**. Node Exporter monte la racine du système hôte en lecture seule pour exposer ses métriques. Les volumes persistants ne remplacent pas une véritable sauvegarde.

### Flux techniques

```text
                 PC Windows (navigateur / SSH)
                                |
                  Réseau Host-Only 192.168.56.0/24
                                |
         SAE-MANAGER .102                    SAE-SRV1 .104
         ├─ Ansible ─────── SSH :22 ────────────────┐
         ├─ Prometheus :9090                       │
         │    ├─ interroge Blackbox :9115          ├─ Nginx 1 :8081
         │    │      └─ sondes HTTP ────────────────┤
         │    │                                     ├─ Nginx 2 :8082
         │    ├─ collecte Node Exporter :9100 ──────┤
         │    └─ transmet les alertes ─┐            └─ Node Exporter :9100
         ├─ Alertmanager :9093 <───────┘
         └─ Grafana :3000 ── requêtes ──> Prometheus :9090
```

**Principe :** Prometheus interroge Blackbox Exporter pour obtenir le résultat des tests HTTP et Node Exporter pour récupérer les métriques du serveur. Le rythme de collecte et d'évaluation est fixé à **15 secondes**. La règle `NginxIndisponible` se déclenche si `probe_success` reste à `0` pendant **30 secondes** ; l'alerte est ensuite envoyée à Alertmanager. Grafana interroge Prometheus pour afficher les états et graphiques.

**À distinguer :** une sonde qui renvoie `0` indique un échec du test HTTP ; une série absente (« No data ») peut aussi être due à une panne de collecte ou de communication.

## 4. Organisation du dépôt

```text
README.md
ansible/
├── inventory.ini
├── site.yml                         # playbook global
├── group_vars/
│   └── manager/vault.yml            # secret Grafana chiffré
├── playbooks/
│   ├── 01_preparation.yml
│   ├── 02_exporters.yml            # ancien fichier, hors déploiement global
│   ├── 03_docker.yml
│   ├── 04_nginx.yml
│   ├── 05_prometheus.yml
│   ├── 06_blackbox.yml
│   ├── 07_alertmanager.yml
│   ├── 08_grafana.yml
│   ├── 09_node_exporter.yml
│   └── simulation/
│       ├── panne_nginx1.yml
│       └── reparer_nginx1.yml
└── roles/
    ├── docker/tasks/
    ├── nginx/{tasks,files}/
    ├── prometheus/{tasks,files}/
    ├── blackbox_exporter/{tasks,files}/
    ├── alertmanager/{tasks,files}/
    ├── node_exporter/{tasks,files}/
    └── grafana/
        ├── tasks/
        ├── templates/grafana.env.j2
        └── files/
            ├── compose.yml
            ├── datasource.yml
            ├── dashboards.yml
            └── dashboards/supervision-nginx.json
```

Le fichier `02_exporters.yml` appartient à une première version du projet (installation Nginx hors conteneur). **Il n'est pas appelé par `site.yml` et ne doit pas être exécuté tel quel** sur l'architecture actuelle.

### Ansible : rôle des fichiers

- **Inventaire** `inventory.ini` : groupes `manager` (connexion locale) et `serveurs_surveilles` (SSH vers `192.168.56.104`).
- **`site.yml`** : importe les playbooks dans cet ordre : préparation → Docker → Nginx → Prometheus → Blackbox → Alertmanager → Node Exporter → Grafana.
- **`playbooks/*.yml`** : sélectionnent les machines cibles, les privilèges et les rôles.
- **`roles/*/tasks/main.yml`** : créent les répertoires, copient les configurations et exécutent Docker Compose.
- **`roles/*/files/compose.yml`** : définissent images, ports, montages et redémarrage des conteneurs.
- **`prometheus/files/prometheus.yml`** : déclare les cibles HTTP et Node Exporter ; **`alertes.yml`** contient la règle d'alerte.
- **`grafana/files/datasource.yml`** : déclare Prometheus comme source de données ; **`dashboards/supervision-nginx.json`** contient les cinq panneaux.
- **`simulation/*.yml`** : arrêt volontaire et réparation conditionnelle de Nginx 1 ; ces tests sont distincts du déploiement normal.

Les adresses IP, ports et certains paramètres sont encore écrits directement dans les fichiers de configuration ; les centraliser dans des variables Ansible serait une amélioration.

## 5. Prérequis et installation

- VirtualBox avec les deux VM Ubuntu et leurs interfaces NAT / Host-Only opérationnelles ;
- accès SSH à SAE-SRV1 avec l'utilisateur `saeadmin` depuis SAE-MANAGER (clé publique autorisée) ;
- Ansible et Git installés sur SAE-MANAGER ;
- mot de passe `sudo` connu et accès au mot de passe **Ansible Vault** ;
- Internet disponible pour l'installation des paquets et le téléchargement des images Docker.

**Particularité observée sur SAE-SRV1 :** le `sudo-rs` livré avec Ubuntu 26.04 a provoqué une erreur d'élévation de privilèges Ansible. Sur cet environnement, l'alternative `sudo` classique a dû être sélectionnée avec `sudo update-alternatives --config sudo`. **Cette correction manuelle préalable n'est pas encore automatisée** : elle doit être documentée pour une réinstallation depuis zéro.

Clonage (avec un compte/une clé ayant accès au dépôt) :

```bash
git clone git@github.com:Llascer/SAE5.02-Supervision-Reseau.git
cd SAE5.02-Supervision-Reseau
```

Contrôle de la connexion :

```bash
ansible -i ansible/inventory.ini all -m ping
```

Validation de la syntaxe :

```bash
ansible-playbook -i ansible/inventory.ini ansible/site.yml --syntax-check --ask-vault-pass
```

### Déploiement principal (une seule commande)

```bash
ansible-playbook -i ansible/inventory.ini ansible/site.yml -K --ask-vault-pass
```

- `-i` : indique l'inventaire ;
- `-K` : demande le mot de passe d'élévation `sudo` ;
- `--ask-vault-pass` : demande le mot de passe du fichier chiffré Vault.

Le déploiement complet a été exécuté avec succès **sur les deux VM déjà préparées** : `failed=0` sur chaque hôte. Une relance sans changement a donné `changed=0` sur les deux VM (SAE-MANAGER `ok=32`, SAE-SRV1 `ok=14`). **Cela valide l'idempotence dans cet état, pas encore une installation de zéro sur des VM neuves.**

### Déploiements ciblés

```bash
ansible-playbook -i ansible/inventory.ini ansible/playbooks/04_nginx.yml -K
ansible-playbook -i ansible/inventory.ini ansible/playbooks/05_prometheus.yml -K --ask-vault-pass
ansible-playbook -i ansible/inventory.ini ansible/playbooks/08_grafana.yml -K --ask-vault-pass
ansible-playbook -i ansible/inventory.ini ansible/playbooks/09_node_exporter.yml -K
```

Le fichier Vault est chargé pour les playbooks ciblant le groupe manager ; le mot de passe Vault est donc requis même si le playbook ne lit pas directement le secret Grafana.

## 6. Vérifications et tests

### Contrôles techniques

Sur SAE-MANAGER :

```bash
sudo docker ps
curl -s 'http://localhost:9090/api/v1/query?query=up'
curl -s 'http://localhost:9090/api/v1/query?query=probe_success'
curl -s http://192.168.56.104:9100/metrics | grep '^node_memory_MemTotal_bytes'
```

Sur SAE-SRV1 :

```bash
sudo docker ps
```

Interfaces accessibles depuis le PC hôte (si les adresses DHCP n'ont pas changé) :

| Service | Adresse |
|---|---|
| Nginx 1 | http://192.168.56.104:8081 |
| Nginx 2 | http://192.168.56.104:8082 |
| Node Exporter | http://192.168.56.104:9100/metrics |
| Prometheus / Targets | http://192.168.56.102:9090/targets |
| Alertmanager | http://192.168.56.102:9093/#/alerts |
| Grafana | http://192.168.56.102:3000 |

Dans Grafana, le tableau de bord **« SAE 5.02 - Supervision réseau »** présente : disponibilité Nginx 1 et 2, pourcentage d'utilisation du CPU, de la RAM et du disque de SAE-SRV1.

### Scénario de panne et réparation (validé)

**État initial :** deux sites affichés **EN LIGNE** dans Grafana et aucune alerte active dans Alertmanager.

**1 — Arrêter Nginx 1 via Ansible :**

```bash
ansible-playbook -i ansible/inventory.ini ansible/playbooks/simulation/panne_nginx1.yml -K
```

**2 — Constater :** Nginx 1 **HORS SERVICE**, Nginx 2 **EN LIGNE** dans Grafana. Après les cycles de collecte/évaluation et le délai de `for: 30s`, l'alerte critique **`NginxIndisponible`** pour `http://192.168.56.104:8081` apparaît dans Alertmanager. **Cette détection et cette alerte ont été observées en conditions réelles.**

**3 — Réparer Nginx 1 via Ansible :**

```bash
ansible-playbook -i ansible/inventory.ini ansible/playbooks/simulation/reparer_nginx1.yml -K
```

**4 — Constater :** les deux indicateurs repassent **EN LIGNE** et l'alerte n'est plus active. **La réparation a été exécutée à la demande : il ne s'agit pas d'une auto-réparation déclenchée automatiquement par Alertmanager.**

**5 — Prouver l'idempotence de la réparation :** rejouer la même commande. Résultat vérifié : `changed=0`, `skipped=1`, `failed=0` lorsque Nginx 1 fonctionne déjà.

> En cas de panne pendant une démo, vérifier les états `docker ps`, les adresses IP et les cibles dans Prometheus avant de conclure à une panne applicative.

## 7. Sécurité et persistance

- **Ansible Vault** chiffre `vault_grafana_admin_password` dans `ansible/group_vars/manager/vault.yml` ; seul le fichier chiffré est versionné.
- Le rôle Grafana génère un fichier d'environnement avec les droits **`0600`** et masque la tâche sensible avec **`no_log: true`**.
- Des montages de configuration et volumes Docker séparent paramètres, conteneurs et données persistantes pour les services concernés.
- Les images sont référencées par **tags de version**, pour limiter les variations imprévues.
- Les ports des interfaces restent accessibles en **HTTP non chiffré** dans ce laboratoire ; ni HTTPS, ni filtrage strict des interfaces ne sont démontrés.
- Aucune sauvegarde/restauration automatisée ni canal de notification externe n'a été validé.

## 8. Problèmes rencontrés et limites

| Problème | Action menée / limite |
|---|---|
| Accès vSphere indisponible | Passage à deux VM VirtualBox |
| Échec de privilèges Ansible avec `sudo-rs` | Sélection manuelle du `sudo` classique sur SAE-SRV1 |
| Erreurs initiales de chemins de rôles et de configuration | Correction des chemins et des noms de fichiers |
| DNS / adaptateur Host-Only et SSH indisponibles | Vérifications réseau et redémarrage de SAE-MANAGER |
| Ralentissements et `soft lockup` sur la VM manager | Incident constaté ; cause racine non confirmée |
| Mot de passe Vault oublié dans une commande | Ajout de `--ask-vault-pass` |
| Push Git rejeté après changements distants | Synchronisation `git pull --rebase`, puis `git push` réussi |

**Limites restantes :** IP DHCP et chemins/IP parfois codés en dur ; pas de déploiement vérifié depuis des VM totalement vierges ; correction `sudo` manuelle sur SRV1 ; pas de HTTPS ni de filtrage réseau renforcé ; pas de notifications externes ni de sauvegarde/restauration automatisée ; environnement hébergé sur un seul ordinateur physique.

## 9. Questions de soutenance et fichiers à montrer

| Question | Où regarder / quoi expliquer |
|---|---|
| Quelle est la commande principale ? | `ansible/site.yml` : `import_playbook` dans l'ordre de déploiement |
| Où Ansible trouve-t-il les serveurs ? | `ansible/inventory.ini` : groupes, adresses et connexion SSH/locale |
| Pourquoi des rôles séparés ? | `ansible/roles/` : modification et redéploiement ciblés |
| Où sont les cibles à surveiller ? | `ansible/roles/prometheus/files/prometheus.yml` |
| Qui effectue les sondes HTTP ? | `ansible/roles/blackbox_exporter/files/blackbox.yml` |
| Où est définie l'alerte ? | `ansible/roles/prometheus/files/alertes.yml` (`for: 30s`) |
| Comment surveiller la RAM ? | `ansible/roles/node_exporter/` + job `node_exporter` dans Prometheus |
| Où sont les graphiques Grafana ? | `ansible/roles/grafana/files/dashboards/supervision-nginx.json` |
| Quel secret protège Vault ? | `ansible/group_vars/manager/vault.yml` : mot de passe administrateur Grafana |
| Comment démontrer une panne ? | `ansible/playbooks/simulation/panne_nginx1.yml` et `reparer_nginx1.yml` |
| Comment prouver l'idempotence ? | Relance de `site.yml` : `changed=0` sur les deux hôtes ; relance de réparation : `changed=0` |
| Quelle limite technique est importante ? | IP en DHCP, vérification sur VM vierges absente, HTTPS et notifications non configurés |

## 10. Démarche de projet et utilisation des outils

Déploiement progressif, vérifications `--syntax-check`, contrôles `docker ps` et HTTP, observation des métriques, simulation d'incident, correction et relance idempotente. Le dépôt GitHub conserve les versions du code ; **la démonstration effective des commandes sur les VM reste indispensable**.

**Usage de l'IA :** assistance utilisée pour structurer certaines configurations et la documentation ; les commandes réellement exécutées, observations et limites sont distinguées des améliorations envisagées. L'objectif est de pouvoir expliquer, modifier et diagnostiquer chaque élément du projet.

---

*Dernière mise à jour documentaire : 14 décembre 2026.*
