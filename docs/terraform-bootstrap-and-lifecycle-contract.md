# TerraVixens — contrat de bootstrap, idempotence et cycle de vie

## Objet

Ce document définit le comportement attendu de TerraVixens depuis des nœuds Talos vierges en mode maintenance jusqu’à un cluster Kubernetes opéré par Argo CD, External Secrets et OpenBao. Il distingue explicitement les opérations déclaratives idempotentes des opérations destructives qui nécessitent une approbation humaine.

## Invariants de sécurité

1. Un `terraform plan -refresh=true` et un `terraform apply` exécutés sur une production stable ne doivent produire aucun changement.
2. Une modification non destructive ne doit jamais déclencher un reset Talos, un ré-bootstrap etcd, une régénération des secrets du cluster ou un effacement de nœud.
3. Une évolution control-plane est sérielle : un nœud à la fois, avec validation de l’API, des nœuds Kubernetes et d’etcd entre deux nœuds.
4. Le token OpenBao de bootstrap n’est ni commité ni un token root. Il doit être un token de service à privilèges minimaux destiné à External Secrets.
5. Un reset, une réinstallation, une suppression de membre etcd ou une réutilisation d’identité ne sont jamais une conséquence implicite d’un `terraform apply` ou `terraform destroy` ordinaire.

## Bootstrap zéro intervention manuelle

### Prérequis

Les machines Talos doivent être accessibles en mode maintenance sur leurs identités réseau déclarées. Le runner Terraform doit détenir les entrées privées hors Git :

- `terraform.tfvars`, permissions restrictives ;
- les credentials du backend state ;
- `.secrets/prod/openbao-token.yaml`, permissions `0600` ;
- un `stringData.token` OpenBao non vide dans ce fichier.

Le token de bootstrap doit disposer uniquement des lectures nécessaires au contrôleur External Secrets, par exemple la politique `vixens-eso-read`. Un token root ou administratif ne doit jamais être placé dans Kubernetes, dans `.secrets` ou dans le state Terraform.

### Séquence

```text
Talos maintenance
  -> terraform apply
  -> MachineConfigs Talos / API Kubernetes
  -> Cilium et prérequis cluster
  -> bootstrap Argo CD
  -> Secret external-secrets/openbao-token créé par Terraform
  -> Argo CD synchronise Vixens
  -> External Secrets lit OpenBao
  -> secrets applicatifs et workloads GitOps convergent
```

Aucune commande `kubectl` manuelle n’est requise dans cette séquence.

### Contrat OpenBao

Terraform utilise `var.paths.openbao_bootstrap_token`, dont le défaut production est :

```text
../../../.secrets/prod/openbao-token.yaml
```

Le module ArgoCD vérifie, avant toute création du Secret Kubernetes :

- l’existence du fichier ;
- sa capacité à être décodé comme YAML ;
- la présence de `stringData.token` ;
- que le token n’est pas vide après trim.

Un prérequis manquant ou invalide fait échouer Terraform explicitement. Aucun fallback Infisical, token hardcodé ou appel manuel `kubectl` n’est accepté.

Le Secret `external-secrets/openbao-token` est déclaré avec `wait_for_service_account_token = false`, puis adopté par les blocs `import` production s’il préexistait.

### Secret dans le state

Le fichier `.secrets` protège contre Git : il ne remplace pas le backend state. Une ressource Terraform déclarative `kubernetes_secret_v1` conserve nécessairement la valeur sensible dans le state pour pouvoir comparer et réconcilier l’objet Kubernetes.

Le state est donc une zone sensible : backend privé, contrôle d’accès minimal, transport protégé, rétention/versioning maîtrisés et procédures de rotation documentées. Les sorties Terraform restent redacted ; aucune valeur de token ne doit être imprimée dans les logs, rapports ou PR.

### Custody of the OpenBao bootstrap bridge

The OpenBao value is a runtime-only sensitive input. A designated OpenBao
custodian issues the least-privilege External Secrets token and injects it into
the authorized Terraform runner through the ignored path for the selected
environment. The value must not be committed, emitted as an output, logged,
placed in tfvars, or rendered into a Git manifest. Terraform may retain the
sensitive value in its protected state only because it reconciles the
Kubernetes Secret.

Terraform is the sole declarative owner of `external-secrets/openbao-token` key `token`.
It declares the exact namespace, name, and key as literals, retains an import
for a pre-existing object, and sets `prevent_destroy` so a normal replacement,
apply, or destroy cannot silently remove the bridge. Core and Argo CD may only
reference it with `tokenSecretRef`; Infra owns the External Secrets resources
that consume it. No GitOps `Secret` manifest, second Terraform resource,
Argo adoption, alias, or dynamically supplied name/namespace/key may own or
adopt this object.

Production bootstrap state is custody material: use the configured remote
backend, encryption, lock, least-privilege ACLs, and retention/versioning
appropriate to the storage service. Do not commit local state, saved plans,
real `*.tfvars`, or token files. The development local backend is an isolated
operator-runner exception; its state directory remains ignored and is never a production backend or a versioned artifact.

External Secrets RBAC must be limited to the required read paths and the
`external-secrets` namespace/service account. Token rotation is a Terraform
custody procedure: custodian provides a replacement runtime input, an
authorized operator obtains independent review of the resulting plan, and
Terraform reconciles the same immutable Secret identity. Rollback restores the
previous custodian-held value through the same path; it does not create a
second Secret or move ownership to Argo. OpenBao auth methods, mounts,
policies, and roles are outside this repository and this bridge change.

Platform admission control remains a dependency outside this repository.

### Future platform controls

Future platform controls are dependencies, not claims satisfied by this PR.
Before any effective migration, retirement, or ownership transfer, independent
platform work must qualify admission control, multi-repository BOM/provenance,
External Secrets RBAC, and the token rotation procedure. This source-only
bridge contract neither creates nor validates those controls, and it does not
change OpenBao auth, mounts, policies, roles, stores, ExternalSecrets, Argo
root ownership, providers, backends, state, or runtime.
A platform-owned control must reject a GitOps `Secret` or competing controller
that attempts to adopt `external-secrets/openbao-token`; TerraVixens documents
that dependency but does not add a cross-cluster admission policy.

## Handoff bootstrap -> GitOps

Terraform possède la création initiale des prérequis de bootstrap. Après la prise de relais, Argo CD/GitOps possède les manifests runtime et les seeds ArgoCD.

En production :

```hcl
argocd_bootstrap_seed_enabled = false
```

Les ressources seed sont alors désactivées dans la configuration et leur état Terraform a été retiré après sauvegarde et vérification des objets GitOps live. Cette règle ne s’applique pas à Cilium, Talos ou aux objets que Terraform doit continuer à réconcilier fonctionnellement.

## Idempotence production

La preuve attendue est systématiquement :

```bash
terraform plan -refresh=true -input=false -lock=true -lock-timeout=2m \
  -detailed-exitcode -var-file=terraform.tfvars
# sortie attendue: 0 et "No changes."

terraform apply -input=false -lock=true -lock-timeout=2m \
  -var-file=terraform.tfvars
# sortie attendue: 0 ajouté, 0 modifié, 0 détruit
```

Ne jamais substituer `-refresh=false`, un message shell synthétique ou un plan généré sans relecture live.

## Évolution du cluster

### MachineConfig et Talos

Les endpoints de `talos_machine_configuration_apply` utilisent l’identité management déclarée (`ip_address`). Les identités bootstrap/VLAN et les endpoints historiques ne doivent pas être réutilisés aveuglément.

Avant un apply control-plane :

1. produire un plan sauvegardé ;
2. lire son JSON et vérifier exhaustivement les adresses/actions ;
3. autoriser un seul `talos_machine_configuration_apply` correspondant au nœud visé ;
4. vérifier que node/endpoint correspondent à l’identité management live ;
5. appliquer ce plan seul ;
6. vérifier `/readyz`, tous les nœuds `Ready`, le quorum et la MachineConfig effective ;
7. seulement alors poursuivre avec le nœud suivant.

`talos_rollout_enabled` reste désactivé hors fenêtre de maintenance. Une évolution d’image Talos utilise le rollout sériel avec préflight de tous les pairs, attente etcd/Kubernetes et reprise idempotente.

### Ajout, remplacement et retrait

- Ajouter un worker ou un control-plane est une opération déclarative, mais un control-plane doit préserver le quorum etcd.
- Remplacer un control-plane suit la règle **replacement first** : joindre et valider le nouveau nœud avant toute suppression de voter.
- Retirer un membre etcd, réutiliser une identité, reset ou réinstaller un nœud exigent une approbation séparée et un runbook de récupération.

## Reset et décommissionnement

Les ressources legacy de reset peuvent rester dans le state pour compatibilité, mais elles ne possèdent plus de provisioner de destruction. Le code ne doit contenir ni `when = destroy` ni appel `talos-reset.sh` pour un changement courant.

Un décommissionnement complet est une procédure distincte et explicitement approuvée : sauvegardes, inventaire, plan d’arrêt des workloads/stateful data, confirmation de perte de données, reset ciblé des seules machines concernées, puis retrait state. Il ne fait pas partie du chemin nominal `terraform destroy`.

## Validation actuelle

Les contrats automatisés couvrent :

- bootstrap OpenBao, fichier hors Git et fail-fast ;
- compatibilité avec les tfvars ignorés existants ;
- handoff des seeds ArgoCD à GitOps ;
- version Cilium déclarée égale au runtime observé ;
- endpoints Talos de gestion et stabilité des adresses legacy ;
- rollout Talos sériel : ordre, préflight, santé, quorum, reprise et noms dupliqués ;
- absence de reset destructif dans le module Talos.

La production a aussi été validée par un `plan -refresh=true` normal sans changement, suivi d’un `apply` normal à zéro ressource modifiée.

## Validation à exécuter dans un lab vierge

Le bootstrap complet depuis machines Talos maintenance doit être exécuté dans un environnement Hyper-V jetable avant de déclarer le parcours neuf certifié end-to-end. La liste exhaustive et les critères d’acceptation sont suivis dans l’issue [#9](https://github.com/charchess/terravixens/issues/9).
