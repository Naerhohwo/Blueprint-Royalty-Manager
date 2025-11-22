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
(define-constant ERR_UNAUTHORIZED u500)
(define-constant ERR_BLUEPRINT_NOT_FOUND u501)
(define-constant ERR_LICENSE_ALREADY_EXISTS u502)
(define-constant ERR_NOT_LICENSED u503)
(define-constant ERR_INSUFFICIENT_ROYALTY_PAYMENT u504)
(define-constant ERR_NO_ROYALTIES_TO_CLAIM u505)
(define-constant ERR_INVALID_ROYALTY_FEE u506)
(define-constant ERR_ZERO_PRODUCTION_UNITS u507)
(define-constant ERR_NOT_OWNER u508)

;;;;;;;;;;;;;;;;;;;;;;;;
;; Data Storage       ;;
;;;;;;;;;;;;;;;;;;;;;;;;

;; Define an NFT to represent ownership of a blueprint design
(define-non-fungible-token blueprint-ip uint)

(define-data-var last-blueprint-id uint u0)

;; Stores the metadata for each blueprint
(define-map blueprint-meta uint {
  name: (string-ascii 64),
  uri: (string-utf8 256), ;; Link to blueprint file hash (e.g., IPFS)
  royalty-per-unit-stx: uint
})

;; Tracks which manufacturers are licensed to use which blueprint
(define-map licenses { blueprint-id: uint, manufacturer: principal } bool)

;; Tracks the amount of unclaimed royalties owed to each blueprint owner
(define-map unclaimed-royalties uint uint)


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Private Helper Functions        ;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-private (is-blueprint-owner (blueprint-id uint) (user principal))
  (is-eq user (unwrap! (nft-get-owner? blueprint-ip blueprint-id) (err ERR_BLUEPRINT_NOT_FOUND)))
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
  (is-some (map-get? licenses { blueprint-id: blueprint-id, manufacturer: manufacturer }))
)


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Public Transactional Functions ;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; A designer registers a new blueprint, minting an IP ownership NFT.
;; @param name: The name of the blueprint.
;; @param uri: A link to the blueprint's data hash.
;; @param royalty-per-unit-stx: The royalty fee in micro-STX for each unit produced.
(define-public (register-blueprint (name (string-ascii 64)) (uri (string-utf8 256)) (royalty-per-unit-stx uint))
  (begin
    (asserts! (> royalty-per-unit-stx u0) (err ERR_INVALID_ROYALTY_FEE))
    (let ((blueprint-id (+ u1 (var-get last-blueprint-id))))
      ;; Mint NFT to the designer
      (try! (nft-mint? blueprint-ip blueprint-id tx-sender))

      (map-set blueprint-meta blueprint-id {
        name: name,
        uri: uri,
        royalty-per-unit-stx: royalty-per-unit-stx
      })
      (map-set unclaimed-royalties blueprint-id u0)
      (var-set last-blueprint-id blueprint-id)
      (ok blueprint-id)
    )
  )
)

;; A manufacturer obtains a license to use a blueprint.
;; This can be free or could be extended to require a one-time fee.
;; This implementation assumes a simple, free license grant by the owner.
;; @param blueprint-id: The ID of the blueprint to license.
;; @param manufacturer: The principal of the manufacturer receiving the license.
(define-public (grant-license (blueprint-id uint) (manufacturer principal))
  (begin
    (asserts! (try! (is-blueprint-owner blueprint-id tx-sender)) (err ERR_NOT_OWNER))
    (asserts! (is-none (map-get? licenses { blueprint-id: blueprint-id, manufacturer: manufacturer })) (err ERR_LICENSE_ALREADY_EXISTS))
    (map-set licenses { blueprint-id: blueprint-id, manufacturer: manufacturer } true)
    (ok true)
  )
)

;; A licensed manufacturer reports the number of units they produced using a blueprint.
;; They must attach the corresponding royalty payment with this transaction.
;; @param blueprint-id: The ID of the blueprint used.
;; @param units-produced: The number of units manufactured.
(define-public (report-production-and-pay-royalties (blueprint-id uint) (units-produced uint))
  (let ((blueprint (unwrap! (map-get? blueprint-meta blueprint-id) (err ERR_BLUEPRINT_NOT_FOUND))))
    (asserts! (is-some (map-get? licenses { blueprint-id: blueprint-id, manufacturer: tx-sender })) (err ERR_NOT_LICENSED))
    (asserts! (> units-produced u0) (err ERR_ZERO_PRODUCTION_UNITS))

    (let ((royalty-fee (get royalty-per-unit-stx blueprint))
          (total-royalty-due (* units-produced (get royalty-per-unit-stx blueprint))))

      ;; Manufacturer pays royalties to the contract
      (stx-transfer? total-royalty-due tx-sender (as-contract tx-sender))

      ;; Add the payment to the pool of unclaimed royalties for that blueprint
      (let ((current-unclaimed (get-unclaimed-royalties blueprint-id)))
        (map-set unclaimed-royalties blueprint-id (+ current-unclaimed total-royalty-due))
        (print { type: "royalty-event", event: "payment-received", blueprint-id: blueprint-id, manufacturer: tx-sender, amount: total-royalty-due })
        (ok true)
      )
    )
  )
)


;; The owner of a blueprint can claim their accumulated, unpaid royalties.
;; @param blueprint-id: The ID of the blueprint whose royalties are being claimed.
(define-public (claim-royalties (blueprint-id uint))
  (begin
    (asserts! (try! (is-blueprint-owner blueprint-id tx-sender)) (err ERR_NOT_OWNER))
    (let ((claimable-amount (get-unclaimed-royalties blueprint-id)))
      (asserts! (> claimable-amount u0) (err ERR_NO_ROYALTIES_TO_CLAIM))

      ;; Transfer the accumulated STX from the contract to the blueprint owner
      (try! (as-contract (stx-transfer? claimable-amount (as-contract tx-sender) tx-sender)))

      ;; Reset the unclaimed royalties for this blueprint to zero
      (map-set unclaimed-royalties blueprint-id u0)
      (print { type: "royalty-event", event: "royalties-claimed", blueprint-id: blueprint-id, owner: tx-sender, amount: claimable-amount })
      (ok claimable-amount)
    )
  )
)