# MediTrack

## À propos

Ce projet consiste à automatiser le déploiement de l'infra du site Meditrack Online,plateforme
dédiée au suivi et à la maintenance du matériel médical pour les hôpitaux et les cliniques en Europe.

L'infrastructure est entièrement automatisée via Terraform pour le provisionnement des ressources AWS 
et Ansible pour la configuration du serveur.

## Prérequis

Les outils suivants doivent être installées/configurés sur votre machine :

- Terraform
- Ansible
- AWS CLI
- Python3
- Une paire de clefs ssh
- Un utilisateur IAM AWS configuré avec le profil `meditrack` 
  via `aws configure --profile meditrack` avec les policy suivantes : AmazonVPCFullAccess, AmazonEC2FullAccess, 
  AmazonS3FullAccess, CloudFrontFullAccess

## Procédure pour le déploiement

### 1. Cloner le dépôt

git clone https://github.com/guillaumefradet/meditrack.git
cd meditrack

### 2. Provisionnement de l'infrastructure via Terraform

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

### 3. Ressources créées sur AWS

Le terraform apply créé les ressources suivantes :

- Key Pairs SSH
- Instance EC2 (t2.micro)
- Bucket S3
- Déploiement du website (aws_s3_object) sur le bucket
- VPC
- Subnet
- Internet Gateway
- Route Table
- Distribution Cloudfront


### 4. Configuration du serveur via Ansible

Récupérer l'IP publique de l'instance EC2 puis mettre à jour le fichier inventory.ini.
Et renseigner le path de votre clef ssh.

```ini
[servers]
 <IP_PUBLIQUE_EC2>
 ansible_ssh_private_key_file=<VOTRE_CLEF_SSH_PUBLIQUE>
```

La configuration peut alors être appliquée via la commande ansible suivante:
```bash
cd ansible
ansible-playbook -i inventory.ini playbook.yml
```

Ansible va : 

- Installer et configurer Nginx
- Sécuriser l'accès SSH
- Configurer le pare-feu UFW
- Déployer le site web sur L'EC2

## Accès au site

L'url du site est alors récupérable sur la console AWS,
dans l'onglet Cloudfront--Distributions-Votre distribution.

