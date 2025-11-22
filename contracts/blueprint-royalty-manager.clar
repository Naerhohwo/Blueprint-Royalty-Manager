;; blueprint-royalty-manager.clar
;;
;; This contract manages intellectual property (IP) for manufacturing blueprints.
;; Designers (IP Owners) can register their blueprints, represented as NFTs.
;; They set a royalty fee per unit produced. Manufacturers can then license
;; these blueprints, report production volumes, and pay royalties, which the
;; IP Owners can claim at any time.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Constants and Error Codes ;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant CONTRACT_ADMIN tx-sender)

;; Error Codes
(define-constant ERR_UNAUTHORIZED (err u500))
(define-constant ERR_BLUEPRINT_NOT_FOUND (err u501))
(define-constant ERR_LICENSE_ALREADY_EXISTS (err u502))
(define-constant ERR_NOT_LICENSED (err u503))
(define-constant ERR_INSUFFICIENT_ROYALTY_PAYMENT (err u504))
(define-constant ERR_NO_ROYALTIES_TO_CLAIM (err u505))
(define-constant ERR_INVALID_ROYALTY_FEE (err u506))
(define-constant ERR_ZERO_PRODUCTION_UNITS (err u507))
(define-constant ERR_NOT_OWNER (err u508))
(define-constant ERR_TRANSFER_FAILED (err u509))

;;;;;;;;;;;;;;;;;;;;;;;;
;; Data Storage       ;;
;;;;;;;;;;;;;;;;;;;;;;;;

;; Define an NFT to represent ownership of a blueprint design
(define-non-fungible-token blueprint-ip uint)

(define-data-var last-blueprint-id uint u0)

;; Stores the metadata for each blueprint
(define-map blueprint-meta uint {
  name: (string-ascii 64),
  uri: (string-utf8 256),
  royalty-per-unit-stx: uint
})

;; Tracks which manufacturers are licensed to use which blueprint
(define-map licenses { blueprint-id: uint, manufacturer: principal } bool)

;; Tracks the amount of unclaimed royalties owed to each blueprint owner
(define-map unclaimed-royalties uint uint)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Private Helper Functions          ;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Returns (ok true) if user is the owner, otherwise returns an error
(define-private (check-is-blueprint-owner (blueprint-id uint) (user principal))
  (match (nft-get-owner? blueprint-ip blueprint-id)
    owner (if (is-eq user owner)
              (ok true)
              ERR_NOT_OWNER)
    ERR_BLUEPRINT_NOT_FOUND
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Public Read-Only Functions ;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Get blueprint metadata
(define-read-only (get-blueprint-info (blueprint-id uint))
  (map-get? blueprint-meta blueprint-id)
)

;; Check the amount of royalties a blueprint owner can claim
(define-read-only (get-unclaimed-royalties (blueprint-id uint))
  (default-to u0 (map-get? unclaimed-royalties blueprint-id))
)

;; Check if a manufacturer is licensed for a specific blueprint
(define-read-only (is-licensed (blueprint-id uint) (manufacturer principal))
  (default-to false (map-get? licenses { blueprint-id: blueprint-id, manufacturer: manufacturer }))
)

;; Get the current blueprint ID counter
(define-read-only (get-last-blueprint-id)
  (var-get last-blueprint-id)
)

;; Check if a user is the owner of a blueprint (read-only version)
(define-read-only (is-blueprint-owner (blueprint-id uint) (user principal))
  (match (nft-get-owner? blueprint-ip blueprint-id)
    owner (is-eq user owner)
    false
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Public Transactional Functions ;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; A designer registers a new blueprint, minting an IP ownership NFT.
;; @param name: The name of the blueprint.
;; @param uri: A link to the blueprint's data hash.
;; @param royalty-per-unit-stx: The royalty fee in micro-STX for each unit produced.
(define-public (register-blueprint (name (string-ascii 64)) (uri (string-utf8 256)) (royalty-per-unit-stx uint))
  (let ((blueprint-id (+ u1 (var-get last-blueprint-id))))
    (asserts! (> royalty-per-unit-stx u0) ERR_INVALID_ROYALTY_FEE)
    ;; Mint NFT to the designer
    (try! (nft-mint? blueprint-ip blueprint-id tx-sender))
    ;; Set blueprint metadata
    (map-set blueprint-meta blueprint-id {
      name: name,
      uri: uri,
      royalty-per-unit-stx: royalty-per-unit-stx
    })
    ;; Initialize unclaimed royalties to zero
    (map-set unclaimed-royalties blueprint-id u0)
    ;; Update the blueprint ID counter
    (var-set last-blueprint-id blueprint-id)
    (ok blueprint-id)
  )
)

;; A manufacturer obtains a license to use a blueprint.
;; Only the blueprint owner can grant licenses.
;; @param blueprint-id: The ID of the blueprint to license.
;; @param manufacturer: The principal of the manufacturer receiving the license.
(define-public (grant-license (blueprint-id uint) (manufacturer principal))
  (begin
    ;; Verify caller is the blueprint owner
    (try! (check-is-blueprint-owner blueprint-id tx-sender))
    ;; Ensure license doesn't already exist
    (asserts! (not (is-licensed blueprint-id manufacturer)) ERR_LICENSE_ALREADY_EXISTS)
    ;; Grant the license
    (map-set licenses { blueprint-id: blueprint-id, manufacturer: manufacturer } true)
    (ok true)
  )
)

;; Revoke a license from a manufacturer.
;; Only the blueprint owner can revoke licenses.
;; @param blueprint-id: The ID of the blueprint.
;; @param manufacturer: The principal of the manufacturer losing the license.
(define-public (revoke-license (blueprint-id uint) (manufacturer principal))
  (begin
    ;; Verify caller is the blueprint owner
    (try! (check-is-blueprint-owner blueprint-id tx-sender))
    ;; Ensure license exists
    (asserts! (is-licensed blueprint-id manufacturer) ERR_NOT_LICENSED)
    ;; Revoke the license
    (map-delete licenses { blueprint-id: blueprint-id, manufacturer: manufacturer })
    (ok true)
  )
)

;; A licensed manufacturer reports the number of units they produced using a blueprint.
;; They must attach the corresponding royalty payment with this transaction.
;; @param blueprint-id: The ID of the blueprint used.
;; @param units-produced: The number of units manufactured.
(define-public (report-production-and-pay-royalties (blueprint-id uint) (units-produced uint))
  (let (
    (blueprint (unwrap! (map-get? blueprint-meta blueprint-id) ERR_BLUEPRINT_NOT_FOUND))
    (manufacturer tx-sender)
  )
    ;; Verify manufacturer has a valid license
    (asserts! (is-licensed blueprint-id manufacturer) ERR_NOT_LICENSED)
    ;; Ensure positive production units
    (asserts! (> units-produced u0) ERR_ZERO_PRODUCTION_UNITS)

    (let (
      (royalty-per-unit (get royalty-per-unit-stx blueprint))
      (total-royalty-due (* units-produced royalty-per-unit))
      (current-unclaimed (get-unclaimed-royalties blueprint-id))
    )
      ;; Transfer royalties from manufacturer to the contract
      (try! (stx-transfer? total-royalty-due manufacturer (as-contract tx-sender)))
      ;; Add the payment to unclaimed royalties pool
      (map-set unclaimed-royalties blueprint-id (+ current-unclaimed total-royalty-due))
      ;; Emit event
      (print { 
        type: "royalty-event", 
        event: "payment-received", 
        blueprint-id: blueprint-id, 
        manufacturer: manufacturer, 
        units: units-produced,
        amount: total-royalty-due 
      })
      (ok total-royalty-due)
    )
  )
)

;; The owner of a blueprint can claim their accumulated, unpaid royalties.
;; @param blueprint-id: The ID of the blueprint whose royalties are being claimed.
(define-public (claim-royalties (blueprint-id uint))
  (let ((owner tx-sender))
    ;; Verify caller is the blueprint owner
    (try! (check-is-blueprint-owner blueprint-id owner))
    (let ((claimable-amount (get-unclaimed-royalties blueprint-id)))
      ;; Ensure there are royalties to claim
      (asserts! (> claimable-amount u0) ERR_NO_ROYALTIES_TO_CLAIM)
      ;; Reset unclaimed royalties before transfer (checks-effects-interactions pattern)
      (map-set unclaimed-royalties blueprint-id u0)
      ;; Transfer STX from contract to the blueprint owner
      (try! (as-contract (stx-transfer? claimable-amount tx-sender owner)))
      ;; Emit event
      (print { 
        type: "royalty-event", 
        event: "royalties-claimed", 
        blueprint-id: blueprint-id, 
        owner: owner, 
        amount: claimable-amount 
      })
      (ok claimable-amount)
    )
  )
)

;; Allow blueprint owner to update the royalty fee for future production reports.
;; @param blueprint-id: The ID of the blueprint to update.
;; @param new-royalty-per-unit-stx: The new royalty fee in micro-STX.
(define-public (update-royalty-fee (blueprint-id uint) (new-royalty-per-unit-stx uint))
  (let ((blueprint (unwrap! (map-get? blueprint-meta blueprint-id) ERR_BLUEPRINT_NOT_FOUND)))
    ;; Verify caller is the blueprint owner
    (try! (check-is-blueprint-owner blueprint-id tx-sender))
    ;; Ensure valid royalty fee
    (asserts! (> new-royalty-per-unit-stx u0) ERR_INVALID_ROYALTY_FEE)
    ;; Update the metadata with new royalty fee
    (map-set blueprint-meta blueprint-id (merge blueprint { royalty-per-unit-stx: new-royalty-per-unit-stx }))
    (print {
      type: "royalty-event",
      event: "royalty-fee-updated",
      blueprint-id: blueprint-id,
      new-fee: new-royalty-per-unit-stx
    })
    (ok true)
  )
)