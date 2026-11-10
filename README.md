# SAÉ 5.02 – Supervision réseau automatisée

## Présentation du projet

Ce projet est réalisé dans le cadre de la SAÉ 5.02 du BUT 3 Réseaux et Télécommunications à l'IUT de Roanne.

L'objectif est de mettre en place une plateforme de supervision réseau permettant de surveiller plusieurs serveurs Linux depuis une interface web.

La plateforme permettra de suivre l'utilisation des ressources des serveurs (CPU, RAM, disque, réseau), de vérifier la disponibilité des services et de détecter les éventuelles pannes.

L'installation et la configuration de l'infrastructure seront automatisées avec Ansible.

## Outils utilisés

- **VMware/vSphere** : hébergement des machines virtuelles.
- **Ubuntu Server** : système d'exploitation des serveurs.
- **Ansible** : automatisation de l'installation et de la configuration.
- **Docker et Docker Compose** : gestion des conteneurs.
- **Prometheus** : collecte et stockage des métriques.
- **Grafana** : visualisation des métriques.
- **Alertmanager** : gestion des alertes.
- **Blackbox Exporter** : vérification de la disponibilité des services web.
- **Node Exporter** : récupération des métriques système.
- **Nginx** : hébergement des sites web de test.

## Architecture prévue

Le projet reposera sur trois machines virtuelles Ubuntu Server :

- **VM1 – SAE-MANAGER** : Ansible, Docker, Prometheus, Grafana, Alertmanager et Blackbox Exporter.
- **VM2 – SAE-SRV1** : Nginx et Node Exporter.
- **VM3 – SAE-SRV2** : Nginx et Node Exporter.

Les quatre outils de supervision sur VM1 seront déployés dans des conteneurs Docker.

Les adresses IP seront définies après vérification du réseau disponible sur vSphere à l'IUT.

## Automatisation avec Ansible

Plusieurs playbooks sont prévus :

- `01_preparation.yml` : préparation des machines et installation des dépendances.
- `02_exporters.yml` : installation de Nginx et Node Exporter.
- `03_supervision.yml` : déploiement des outils de supervision.
- `04_securite.yml` : configuration du pare-feu et sécurisation des accès.
- `05_verification.yml` : vérification du fonctionnement des services.

Un playbook principal `site.yml` permettra de lancer les différentes étapes.

## Démonstration prévue

Pour vérifier le fonctionnement de la plateforme, je prévois de :

1. Déployer l'infrastructure à l'aide d'Ansible.
2. Consulter les métriques des deux serveurs dans Grafana.
3. Arrêter Nginx sur l'un des serveurs pour simuler une panne.
4. Vérifier que Prometheus détecte le problème et génère une alerte.
5. Redémarrer Nginx et vérifier le retour à la normale.
