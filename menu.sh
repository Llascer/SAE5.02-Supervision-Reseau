#!/bin/bash

# Menu interactif - SAÉ 5.02
PROJET="$HOME/SAE5.02-Supervision-Reseau"
cd "$PROJET" || exit 1

while true; do
    CHOIX=$(whiptail --title "SAE 5.02 - Supervision réseau" \
        --menu "Choisissez une action :" 20 70 10 \
        "1" "Déployer la plateforme" \
        "2" "Vérifier l'idempotence" \
        "3" "Simuler une panne Nginx 1" \
        "4" "Réparer Nginx 1" \
        "5" "Vérifier les conteneurs Docker" \
        "6" "Afficher les liens des interfaces" \
	"7" "Arrêter tous les services" \
        "0" "Quitter" \
        3>&1 1>&2 2>&3)

    [ $? -ne 0 ] && break

    clear

    case "$CHOIX" in
        1|2)
            ansible-playbook -i ansible/inventory.ini ansible/site.yml -K --ask-vault-pass
            ;;
        3)
            ansible-playbook -i ansible/inventory.ini \
                ansible/playbooks/simulation/panne_nginx1.yml -K
            ;;
        4)
            ansible-playbook -i ansible/inventory.ini \
                ansible/playbooks/simulation/reparer_nginx1.yml -K
            ;;
        5)
            ansible-playbook -i ansible/inventory.ini \
                ansible/playbooks/10_verifier_conteneurs.yml \
		-K --ask-vault-pass
            ;;
        6)
            echo "Grafana      : http://192.168.56.102:3000"
            echo "Prometheus   : http://192.168.56.102:9090"
            echo "Alertmanager : http://192.168.56.102:9093"
            echo "Nginx 1      : http://192.168.56.104:8081"
            echo "Nginx 2      : http://192.168.56.104:8082"
            ;;
        7)
            if whiptail --title "Confirmation" \
                --yesno "Arrêter tous les services de supervision et les deux Nginx ?" 10 65; then

                echo "Arrêt des conteneurs sur SAE-MANAGER..."
                sudo docker stop sae-grafana sae-prometheus sae-alertmanager sae-blackbox

                echo "Arrêt des conteneurs sur SAE-SRV1..."
                ansible -i ansible/inventory.ini sae-srv1 \
                    -b -K -m command \
                    -a "docker stop sae-nginx1 sae-nginx2 sae-node-exporter"
            fi
            ;;
        0)
            break
            ;;
    esac

    echo
    read -rp "Appuyez sur Entrée pour revenir au menu..."
done

clear
echo "Fin du programme."
