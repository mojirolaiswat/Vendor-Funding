;; Invoice Marketplace - Decentralized Factoring Platform Contract
;; Enables businesses to receive immediate payment for outstanding invoices by selling them
;; at a discount to investors. Investors profit from the difference between the purchase price
;; and the full invoice value when debtors pay at maturity. The platform supports competitive
;; bidding, tracks participant creditworthiness, and automates payment settlements.

;; Transaction failure error codes
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant ERR-INVALID-AMOUNT (err u400))
(define-constant ERR-INVALID-DISCOUNT (err u402))
(define-constant ERR-ALREADY-FUNDED (err u410))
(define-constant ERR-NOT-FUNDED (err u411))
(define-constant ERR-EXPIRED (err u412))
(define-constant ERR-INSUFFICIENT-BALANCE (err u413))
(define-constant ERR-ALREADY-PAID (err u414))
(define-constant ERR-INVALID-STATE (err u415))
(define-constant ERR-FORBIDDEN (err u403))
(define-constant ERR-INVALID-DUE-DATE (err u416))
(define-constant ERR-SELF-TRANSACTION (err u417))
(define-constant ERR-INVALID-PRINCIPAL (err u418))
(define-constant ERR-INVALID-METADATA (err u419))

;; Contract administrator address
(define-constant admin-address tx-sender)

;; Platform transaction fee in basis points (250 = 2.5%)
(define-constant fee-basis-points u250)

;; Maximum permitted discount rate in basis points (2000 = 20%)
(define-constant max-discount-basis-points u2000)

;; Invoice state constants
(define-constant state-pending u0)
(define-constant state-funded u1)
(define-constant state-settled u2)
(define-constant state-defaulted u3)
(define-constant state-cancelled u4)

;; Invoice data storage mapping
(define-map invoices
  { id: uint }
  {
    seller: principal,
    debtor: principal,
    face-value: uint,
    discount-bps: uint,
    advance-amount: uint,
    due-block: uint,
    created-at: uint,
    state: uint,
    buyer: (optional principal),
    funded-at: (optional uint),
    paid-at: (optional uint),
    metadata-url: (string-utf8 256)
  }
)

;; User reputation and transaction history
(define-map users
  { address: principal }
  {
    total-issued: uint,
    total-purchased: uint,
    successful-payments: uint,
    defaults: uint,
    reputation-score: uint,
    verified: bool
  }
)

;; Competitive bid storage for investors
(define-map bids
  { invoice-id: uint, bidder: principal }
  {
    discount-bps: uint,
    offer-amount: uint,
    expires-at: uint,
    active: bool
  }
)

;; Authorized identity verifiers registry
(define-map verifiers
  { address: principal }
  { authorized: bool }
)

;; Next available invoice identifier
(define-data-var invoice-counter uint u1)

;; Accumulated platform revenue
(define-data-var fee-pool uint u0)

;; Total transaction volume
(define-data-var total-volume uint u0)

;; Emergency shutdown flag
(define-data-var paused bool false)

;; Retrieve invoice by identifier
(define-read-only (get-invoice (id uint))
  (map-get? invoices { id: id })
)

;; Retrieve user profile with defaults for new users
(define-read-only (get-user (address principal))
  (default-to
    { 
      total-issued: u0, 
      total-purchased: u0, 
      successful-payments: u0, 
      defaults: u0, 
      reputation-score: u50, 
      verified: false 
    }
    (map-get? users { address: address })
  )
)

;; Retrieve bid information
(define-read-only (get-bid (invoice-id uint) (bidder principal))
  (map-get? bids { invoice-id: invoice-id, bidder: bidder })
)

;; Calculate advance amount after discount
(define-read-only (calculate-advance (face-value uint) (discount-bps uint))
  (let ((discount (/ (* face-value discount-bps) u10000)))
    (- face-value discount)
  )
)

;; Calculate platform fee
(define-read-only (calculate-fee (amount uint))
  (/ (* amount fee-basis-points) u10000)
)

;; Platform statistics
(define-read-only (get-stats)
  {
    total-invoices: (- (var-get invoice-counter) u1),
    fee-balance: (var-get fee-pool),
    volume: (var-get total-volume),
    paused: (var-get paused)
  }
)

;; Check if invoice is past due
(define-read-only (is-overdue (id uint))
  (match (get-invoice id)
    invoice (> block-height (get due-block invoice))
    true
  )
)

;; Check verifier authorization status
(define-read-only (is-verifier (address principal))
  (default-to false (get authorized (map-get? verifiers { address: address })))
)

;; Update user reputation based on payment outcome
(define-private (update-reputation (address principal) (success bool))
  (let ((profile (get-user address)))
    (map-set users
      { address: address }
      (merge profile
        (if success
          (let ((new-score (+ (get reputation-score profile) u5)))
            { 
              successful-payments: (+ (get successful-payments profile) u1),
              defaults: (get defaults profile),
              reputation-score: (if (> new-score u100) u100 new-score)
            }
          )
          (let ((current-score (get reputation-score profile)))
            { 
              successful-payments: (get successful-payments profile),
              defaults: (+ (get defaults profile) u1),
              reputation-score: (if (< current-score u10) u0 (- current-score u10))
            }
          )
        )
      )
    )
  )
)

;; Validate discount rate
(define-private (valid-discount (discount-bps uint))
  (and (> discount-bps u0) (<= discount-bps max-discount-basis-points))
)

;; Validate positive amount
(define-private (valid-amount (amount uint))
  (> amount u0)
)

;; Validate future due date
(define-private (valid-due-date (due-block uint))
  (> due-block block-height)
)

;; Validate principal address
(define-private (valid-principal (address principal))
  (and 
    (is-standard address)
    (not (is-eq address 'SP000000000000000000002Q6VF78))
    (not (is-eq address admin-address))
  )
)

;; Validate metadata URL format
(define-private (valid-metadata (url (string-utf8 256)))
  (and 
    (> (len url) u0)
    (<= (len url) u256)
    (or 
      (is-eq (unwrap-panic (slice? url u0 u8)) u"https://")
      (is-eq (unwrap-panic (slice? url u0 u7)) u"ipfs://")
    )
  )
)

;; Sanitize principal input
(define-private (sanitize-principal (address principal))
  (if (valid-principal address) address admin-address)
)

;; Create new invoice listing
(define-public (create-invoice 
  (debtor principal) 
  (face-value uint) 
  (discount-bps uint) 
  (due-block uint) 
  (metadata-url (string-utf8 256))
)
  (let (
    (id (var-get invoice-counter))
    (advance-amount (calculate-advance face-value discount-bps))
    (seller tx-sender)
  )
    (asserts! (not (var-get paused)) ERR-UNAUTHORIZED)
    (asserts! (valid-amount face-value) ERR-INVALID-AMOUNT)
    (asserts! (valid-discount discount-bps) ERR-INVALID-DISCOUNT)
    (asserts! (valid-due-date due-block) ERR-INVALID-DUE-DATE)
    (asserts! (valid-principal debtor) ERR-INVALID-PRINCIPAL)
    (asserts! (valid-metadata metadata-url) ERR-INVALID-METADATA)
    (asserts! (not (is-eq debtor seller)) ERR-SELF-TRANSACTION)
    (asserts! (is-none (get-invoice id)) ERR-ALREADY-EXISTS)
    
    (map-set invoices
      { id: id }
      {
        seller: seller,
        debtor: debtor,
        face-value: face-value,
        discount-bps: discount-bps,
        advance-amount: advance-amount,
        due-block: due-block,
        created-at: block-height,
        state: state-pending,
        buyer: none,
        funded-at: none,
        paid-at: none,
        metadata-url: metadata-url
      }
    )
    
    (let ((seller-profile (get-user seller)))
      (map-set users
        { address: seller }
        (merge seller-profile { total-issued: (+ (get total-issued seller-profile) u1) })
      )
    )
    
    (var-set invoice-counter (+ id u1))
    
    (ok id)
  )
)

;; Fund invoice with immediate payment
(define-public (fund-invoice (id uint))
  (let (
    (invoice (unwrap! (get-invoice id) ERR-NOT-FOUND))
    (buyer tx-sender)
    (advance-amount (get advance-amount invoice))
    (fee (calculate-fee advance-amount))
    (payout (- advance-amount fee))
  )
    (asserts! (not (var-get paused)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state invoice) state-pending) ERR-ALREADY-FUNDED)
    (asserts! (not (is-overdue id)) ERR-EXPIRED)
    (asserts! (not (is-eq buyer (get seller invoice))) ERR-SELF-TRANSACTION)
    
    (try! (stx-transfer? payout buyer (get seller invoice)))
    (try! (stx-transfer? fee buyer admin-address))
    
    (map-set invoices
      { id: id }
      (merge invoice {
        state: state-funded,
        buyer: (some buyer),
        funded-at: (some block-height)
      })
    )
    
    (let ((buyer-profile (get-user buyer)))
      (map-set users
        { address: buyer }
        (merge buyer-profile { total-purchased: (+ (get total-purchased buyer-profile) u1) })
      )
    )
    
    (var-set fee-pool (+ (var-get fee-pool) fee))
    (var-set total-volume (+ (var-get total-volume) advance-amount))
    
    (ok true)
  )
)

;; Settle invoice with full payment
(define-public (pay-invoice (id uint))
  (let (
    (invoice (unwrap! (get-invoice id) ERR-NOT-FOUND))
    (payer tx-sender)
    (face-value (get face-value invoice))
    (buyer (unwrap! (get buyer invoice) ERR-NOT-FUNDED))
  )
    (asserts! (not (var-get paused)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state invoice) state-funded) ERR-INVALID-STATE)
    (asserts! (or (is-eq payer (get debtor invoice)) (is-eq payer (get seller invoice))) ERR-FORBIDDEN)
    
    (try! (stx-transfer? face-value payer buyer))
    
    (map-set invoices
      { id: id }
      (merge invoice {
        state: state-settled,
        paid-at: (some block-height)
      })
    )
    
    (update-reputation (get seller invoice) true)
    (update-reputation buyer true)
    
    (ok true)
  )
)

;; Mark invoice as defaulted
(define-public (default-invoice (id uint))
  (let (
    (invoice (unwrap! (get-invoice id) ERR-NOT-FOUND))
    (caller tx-sender)
    (buyer (unwrap! (get buyer invoice) ERR-NOT-FUNDED))
  )
    (asserts! (or (is-eq caller buyer) (is-eq caller admin-address)) ERR-FORBIDDEN)
    (asserts! (is-eq (get state invoice) state-funded) ERR-INVALID-STATE)
    (asserts! (is-overdue id) ERR-EXPIRED)
    
    (map-set invoices
      { id: id }
      (merge invoice { state: state-defaulted })
    )
    
    (update-reputation (get seller invoice) false)
    
    (ok true)
  )
)

;; Cancel unfunded invoice
(define-public (cancel-invoice (id uint))
  (let (
    (invoice (unwrap! (get-invoice id) ERR-NOT-FOUND))
    (caller tx-sender)
  )
    (asserts! (is-eq caller (get seller invoice)) ERR-FORBIDDEN)
    (asserts! (is-eq (get state invoice) state-pending) ERR-INVALID-STATE)
    
    (map-set invoices
      { id: id }
      (merge invoice { state: state-cancelled })
    )
    
    (ok true)
  )
)

;; Submit competitive bid
(define-public (place-bid (id uint) (discount-bps uint) (expires-at uint))
  (let (
    (invoice (unwrap! (get-invoice id) ERR-NOT-FOUND))
    (bidder tx-sender)
    (offer-amount (calculate-advance (get face-value invoice) discount-bps))
  )
    (asserts! (not (var-get paused)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state invoice) state-pending) ERR-INVALID-STATE)
    (asserts! (valid-discount discount-bps) ERR-INVALID-DISCOUNT)
    (asserts! (> expires-at block-height) ERR-INVALID-DUE-DATE)
    (asserts! (not (is-eq bidder (get seller invoice))) ERR-SELF-TRANSACTION)
    
    (map-set bids
      { invoice-id: id, bidder: bidder }
      {
        discount-bps: discount-bps,
        offer-amount: offer-amount,
        expires-at: expires-at,
        active: true
      }
    )
    
    (ok true)
  )
)

;; Accept bid and execute funding
(define-public (accept-bid (id uint) (bidder principal))
  (let (
    (invoice (unwrap! (get-invoice id) ERR-NOT-FOUND))
    (bid (unwrap! (get-bid id bidder) ERR-NOT-FOUND))
    (seller tx-sender)
    (offer-amount (get offer-amount bid))
    (fee (calculate-fee offer-amount))
    (payout (- offer-amount fee))
  )
    (asserts! (not (var-get paused)) ERR-UNAUTHORIZED)
    (asserts! (is-eq seller (get seller invoice)) ERR-FORBIDDEN)
    (asserts! (is-eq (get state invoice) state-pending) ERR-INVALID-STATE)
    (asserts! (get active bid) ERR-INVALID-STATE)
    (asserts! (> (get expires-at bid) block-height) ERR-EXPIRED)
    (asserts! (valid-principal bidder) ERR-INVALID-PRINCIPAL)
    
    (try! (stx-transfer? payout bidder seller))
    (try! (stx-transfer? fee bidder admin-address))
    
    (map-set invoices
      { id: id }
      (merge invoice {
        state: state-funded,
        buyer: (some bidder),
        funded-at: (some block-height),
        discount-bps: (get discount-bps bid),
        advance-amount: offer-amount
      })
    )
    
    (map-set bids
      { invoice-id: id, bidder: bidder }
      (merge bid { active: false })
    )
    
    (var-set fee-pool (+ (var-get fee-pool) fee))
    (var-set total-volume (+ (var-get total-volume) offer-amount))
    
    (ok true)
  )
)

;; Grant user verification
(define-public (verify-user (address principal))
  (let ((validated (sanitize-principal address)))
    (asserts! (or 
      (is-eq tx-sender admin-address) 
      (is-verifier tx-sender)
    ) ERR-FORBIDDEN)
    (asserts! (valid-principal validated) ERR-INVALID-PRINCIPAL)
    
    (let ((profile (get-user validated)))
      (map-set users
        { address: validated }
        (merge profile { verified: true })
      )
    )
    
    (ok true)
  )
)

;; Add authorized verifier
(define-public (add-verifier (address principal))
  (begin
    (asserts! (is-eq tx-sender admin-address) ERR-FORBIDDEN)
    (asserts! (valid-principal address) ERR-INVALID-PRINCIPAL)
    
    (map-set verifiers
      { address: address }
      { authorized: true }
    )
    
    (ok true)
  )
)

;; Remove verifier authorization
(define-public (remove-verifier (address principal))
  (let ((validated (sanitize-principal address)))
    (asserts! (is-eq tx-sender admin-address) ERR-FORBIDDEN)
    (asserts! (valid-principal validated) ERR-INVALID-PRINCIPAL)
    
    (map-set verifiers
      { address: validated }
      { authorized: false }
    )
    
    (ok true)
  )
)

;; Emergency pause activation
(define-public (pause)
  (begin
    (asserts! (is-eq tx-sender admin-address) ERR-FORBIDDEN)
    (var-set paused true)
    (ok true)
  )
)

;; Resume operations
(define-public (resume)
  (begin
    (asserts! (is-eq tx-sender admin-address) ERR-FORBIDDEN)
    (var-set paused false)
    (ok true)
  )
)

;; Withdraw platform fees
(define-public (withdraw-fees (amount uint))
  (begin
    (asserts! (is-eq tx-sender admin-address) ERR-FORBIDDEN)
    (asserts! (<= amount (var-get fee-pool)) ERR-INSUFFICIENT-BALANCE)
    
    (try! (stx-transfer? amount (as-contract tx-sender) admin-address))
    (var-set fee-pool (- (var-get fee-pool) amount))
    
    (ok true)
  )
)