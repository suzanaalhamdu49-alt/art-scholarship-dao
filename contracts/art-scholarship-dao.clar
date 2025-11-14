;; Art Scholarship DAO - Empowering Digital Artists Through Community Governance
;; A decentralized platform for funding emerging digital artists via transparent voting

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-voting-closed (err u106))
(define-constant err-voting-active (err u107))
(define-constant err-already-voted (err u108))
(define-constant err-not-approved (err u109))
(define-constant err-already-withdrawn (err u110))
(define-constant err-invalid-status (err u111))
(define-constant err-quorum-not-met (err u112))
(define-constant err-paused (err u113))
(define-constant err-invalid-voter (err u114))
(define-constant err-invalid-round (err u115))

;; Voting parameters
(define-constant voting-period-blocks u1008) ;; Approximately 7 days
(define-constant quorum-percentage u20) ;; 20% of total voting power
(define-constant approval-threshold u60) ;; 60% approval needed

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var application-counter uint u0)
(define-data-var round-counter uint u0)
(define-data-var total-voting-power uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var total-scholarships-awarded uint u0)

;; Application statuses: pending, voting, approved, rejected, withdrawn
(define-map applications
  uint
  {
    artist: principal,
    portfolio-url: (string-ascii 256),
    project-description: (string-utf8 500),
    funding-amount: uint,
    round-id: uint,
    submission-block: uint,
    status: (string-ascii 20),
    votes-for: uint,
    votes-against: uint,
    total-voters: uint
  }
)

;; Track voter registration and power
(define-map voters
  principal
  {
    voting-power: uint,
    registration-block: uint,
    total-votes-cast: uint,
    delegated-to: (optional principal)
  }
)

;; Track votes per application
(define-map votes
  { application-id: uint, voter: principal }
  {
    support: bool,
    voting-power: uint,
    block-height: uint
  }
)

;; Scholarship rounds
(define-map rounds
  uint
  {
    start-block: uint,
    end-block: uint,
    total-applications: uint,
    total-funds-allocated: uint,
    status: (string-ascii 20)
  }
)

;; Artist reputation tracking
(define-map artist-stats
  principal
  {
    total-applications: uint,
    approved-scholarships: uint,
    total-funding-received: uint,
    completed-milestones: uint,
    reputation-score: uint
  }
)

;; Milestone tracking
(define-map milestones
  { application-id: uint, milestone-id: uint }
  {
    description: (string-utf8 200),
    completed: bool,
    completion-block: uint
  }
)

(define-map application-milestones-count
  uint
  uint
)

;; Treasury contributions tracking
(define-map contributions
  { contributor: principal, contribution-id: uint }
  {
    amount: uint,
    block-height: uint
  }
)

(define-map contributor-total
  principal
  uint
)

;; Withdrawn scholarships tracking
(define-map withdrawn-scholarships
  uint
  {
    withdrawn: bool,
    withdrawal-block: uint
  }
)

;; Read-only functions
(define-read-only (get-application (application-id uint))
  (map-get? applications application-id)
)

(define-read-only (get-voter-info (voter principal))
  (map-get? voters voter)
)

(define-read-only (get-vote (application-id uint) (voter principal))
  (map-get? votes { application-id: application-id, voter: voter })
)

(define-read-only (get-round (round-id uint))
  (map-get? rounds round-id)
)

(define-read-only (get-artist-stats (artist principal))
  (map-get? artist-stats artist)
)

(define-read-only (get-milestone (application-id uint) (milestone-id uint))
  (map-get? milestones { application-id: application-id, milestone-id: milestone-id })
)

(define-read-only (get-treasury-balance)
  (ok (var-get treasury-balance))
)

(define-read-only (get-total-voting-power)
  (ok (var-get total-voting-power))
)

(define-read-only (get-application-count)
  (ok (var-get application-counter))
)

(define-read-only (get-round-count)
  (ok (var-get round-counter))
)

(define-read-only (is-paused)
  (ok (var-get contract-paused))
)

(define-read-only (calculate-quorum (round-id uint))
  (let
    (
      (total-power (var-get total-voting-power))
      (required-quorum (/ (* total-power quorum-percentage) u100))
    )
    (ok required-quorum)
  )
)

(define-read-only (has-user-voted (application-id uint) (voter principal))
  (is-some (map-get? votes { application-id: application-id, voter: voter }))
)

;; Private functions
(define-private (check-paused)
  (if (var-get contract-paused)
    err-paused
    (ok true)
  )
)

(define-private (update-artist-stats-on-submission (artist principal))
  (let
    (
      (current-stats (default-to 
        { total-applications: u0, approved-scholarships: u0, total-funding-received: u0, 
          completed-milestones: u0, reputation-score: u0 }
        (map-get? artist-stats artist)
      ))
    )
    (map-set artist-stats artist
      (merge current-stats { total-applications: (+ (get total-applications current-stats) u1) })
    )
  )
)

(define-private (update-artist-stats-on-approval (artist principal) (amount uint))
  (let
    (
      (current-stats (default-to 
        { total-applications: u0, approved-scholarships: u0, total-funding-received: u0, 
          completed-milestones: u0, reputation-score: u0 }
        (map-get? artist-stats artist)
      ))
    )
    (map-set artist-stats artist
      (merge current-stats 
        { 
          approved-scholarships: (+ (get approved-scholarships current-stats) u1),
          total-funding-received: (+ (get total-funding-received current-stats) amount),
          reputation-score: (+ (get reputation-score current-stats) u10)
        }
      )
    )
  )
)

;; Public functions

;; Register as a voter with voting power
(define-public (register-voter (power uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (> power u0) err-invalid-amount)
    (asserts! (is-none (map-get? voters caller)) err-already-exists)
    (try! (check-paused))
    (map-set voters caller
      {
        voting-power: power,
        registration-block: stacks-block-height,
        total-votes-cast: u0,
        delegated-to: none
      }
    )
    (var-set total-voting-power (+ (var-get total-voting-power) power))
    (ok true)
  )
)

;; Update voter power
(define-public (update-voting-power (new-power uint))
  (let
    (
      (caller tx-sender)
      (voter-info (unwrap! (map-get? voters caller) err-not-found))
      (old-power (get voting-power voter-info))
    )
    (asserts! (> new-power u0) err-invalid-amount)
    (try! (check-paused))
    (map-set voters caller (merge voter-info { voting-power: new-power }))
    (var-set total-voting-power (- (+ (var-get total-voting-power) new-power) old-power))
    (ok true)
  )
)

;; Delegate voting power
(define-public (delegate-vote (delegate principal))
  (let
    (
      (caller tx-sender)
      (voter-info (unwrap! (map-get? voters caller) err-not-found))
    )
    (asserts! (not (is-eq caller delegate)) err-unauthorized)
    (asserts! (is-some (map-get? voters delegate)) err-invalid-voter)
    (try! (check-paused))
    (map-set voters caller (merge voter-info { delegated-to: (some delegate) }))
    (ok true)
  )
)

;; Start a new scholarship round
(define-public (initiate-round (duration-blocks uint))
  (let
    (
      (new-round-id (+ (var-get round-counter) u1))
      (start-block stacks-block-height)
      (end-block (+ stacks-block-height duration-blocks))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (try! (check-paused))
    (map-set rounds new-round-id
      {
        start-block: start-block,
        end-block: end-block,
        total-applications: u0,
        total-funds-allocated: u0,
        status: "active"
      }
    )
    (var-set round-counter new-round-id)
    (ok new-round-id)
  )
)

;; Submit scholarship application
(define-public (submit-application 
    (portfolio-url (string-ascii 256))
    (project-description (string-utf8 500))
    (funding-amount uint)
    (round-id uint)
  )
  (let
    (
      (caller tx-sender)
      (new-app-id (+ (var-get application-counter) u1))
      (round-info (unwrap! (map-get? rounds round-id) err-invalid-round))
    )
    (asserts! (> funding-amount u0) err-invalid-amount)
    (asserts! (is-eq (get status round-info) "active") err-invalid-status)
    (try! (check-paused))
    (map-set applications new-app-id
      {
        artist: caller,
        portfolio-url: portfolio-url,
        project-description: project-description,
        funding-amount: funding-amount,
        round-id: round-id,
        submission-block: stacks-block-height,
        status: "voting",
        votes-for: u0,
        votes-against: u0,
        total-voters: u0
      }
    )
    (var-set application-counter new-app-id)
    (update-artist-stats-on-submission caller)
    (map-set rounds round-id 
      (merge round-info { total-applications: (+ (get total-applications round-info) u1) })
    )
    (ok new-app-id)
  )
)

;; Cast vote on application
(define-public (cast-vote (application-id uint) (support bool))
  (let
    (
      (caller tx-sender)
      (voter-info (unwrap! (map-get? voters caller) err-invalid-voter))
      (application (unwrap! (map-get? applications application-id) err-not-found))
      (effective-voter (default-to caller (get delegated-to voter-info)))
      (voting-power (get voting-power voter-info))
    )
    (asserts! (is-eq (get status application) "voting") err-voting-closed)
    (asserts! (is-none (map-get? votes { application-id: application-id, voter: caller })) err-already-voted)
    (try! (check-paused))
    (map-set votes { application-id: application-id, voter: caller }
      {
        support: support,
        voting-power: voting-power,
        block-height: stacks-block-height
      }
    )
    (if support
      (map-set applications application-id
        (merge application 
          { 
            votes-for: (+ (get votes-for application) voting-power),
            total-voters: (+ (get total-voters application) u1)
          }
        )
      )
      (map-set applications application-id
        (merge application 
          { 
            votes-against: (+ (get votes-against application) voting-power),
            total-voters: (+ (get total-voters application) u1)
          }
        )
      )
    )
    (map-set voters caller
      (merge voter-info { total-votes-cast: (+ (get total-votes-cast voter-info) u1) })
    )
    (ok true)
  )
)

;; Finalize application after voting
(define-public (finalize-application (application-id uint))
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
      (votes-for (get votes-for application))
      (votes-against (get votes-against application))
      (total-votes (+ votes-for votes-against))
      (approval-percentage (if (> total-votes u0) (/ (* votes-for u100) total-votes) u0))
      (quorum-required (unwrap! (calculate-quorum (get round-id application)) err-invalid-round))
    )
    (asserts! (is-eq (get status application) "voting") err-invalid-status)
    (asserts! (>= total-votes quorum-required) err-quorum-not-met)
    (try! (check-paused))
    (if (>= approval-percentage approval-threshold)
      (begin
        (map-set applications application-id (merge application { status: "approved" }))
        (update-artist-stats-on-approval (get artist application) (get funding-amount application))
        (ok true)
      )
      (begin
        (map-set applications application-id (merge application { status: "rejected" }))
        (ok false)
      )
    )
  )
)

;; Contribute to treasury
(define-public (contribute-funds (amount uint))
  (let
    (
      (caller tx-sender)
      (current-total (default-to u0 (map-get? contributor-total caller)))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (try! (check-paused))
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    (map-set contributor-total caller (+ current-total u1))
    (map-set contributions { contributor: caller, contribution-id: (+ current-total u1) }
      {
        amount: amount,
        block-height: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Withdraw approved scholarship
(define-public (withdraw-scholarship (application-id uint))
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
      (caller tx-sender)
      (funding-amount (get funding-amount application))
      (already-withdrawn (default-to { withdrawn: false, withdrawal-block: u0 } 
        (map-get? withdrawn-scholarships application-id)))
    )
    (asserts! (is-eq caller (get artist application)) err-unauthorized)
    (asserts! (is-eq (get status application) "approved") err-not-approved)
    (asserts! (not (get withdrawn already-withdrawn)) err-already-withdrawn)
    (asserts! (>= (var-get treasury-balance) funding-amount) err-insufficient-funds)
    (try! (check-paused))
    (try! (as-contract (stx-transfer? funding-amount tx-sender caller)))
    (var-set treasury-balance (- (var-get treasury-balance) funding-amount))
    (var-set total-scholarships-awarded (+ (var-get total-scholarships-awarded) u1))
    (map-set withdrawn-scholarships application-id
      {
        withdrawn: true,
        withdrawal-block: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Add milestone to application
(define-public (add-milestone (application-id uint) (description (string-utf8 200)))
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
      (caller tx-sender)
      (milestone-count (default-to u0 (map-get? application-milestones-count application-id)))
      (new-milestone-id (+ milestone-count u1))
    )
    (asserts! (is-eq caller (get artist application)) err-unauthorized)
    (try! (check-paused))
    (map-set milestones { application-id: application-id, milestone-id: new-milestone-id }
      {
        description: description,
        completed: false,
        completion-block: u0
      }
    )
    (map-set application-milestones-count application-id new-milestone-id)
    (ok new-milestone-id)
  )
)

;; Complete milestone
(define-public (complete-milestone (application-id uint) (milestone-id uint))
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
      (caller tx-sender)
      (milestone (unwrap! (map-get? milestones { application-id: application-id, milestone-id: milestone-id }) err-not-found))
      (artist-info (unwrap! (map-get? artist-stats caller) err-not-found))
    )
    (asserts! (is-eq caller (get artist application)) err-unauthorized)
    (asserts! (not (get completed milestone)) err-invalid-status)
    (try! (check-paused))
    (map-set milestones { application-id: application-id, milestone-id: milestone-id }
      (merge milestone { completed: true, completion-block: stacks-block-height })
    )
    (map-set artist-stats caller
      (merge artist-info 
        { 
          completed-milestones: (+ (get completed-milestones artist-info) u1),
          reputation-score: (+ (get reputation-score artist-info) u5)
        }
      )
    )
    (ok true)
  )
)

;; Close a scholarship round
(define-public (close-round (round-id uint))
  (let
    (
      (round-info (unwrap! (map-get? rounds round-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status round-info) "active") err-invalid-status)
    (try! (check-paused))
    (map-set rounds round-id (merge round-info { status: "closed" }))
    (ok true)
  )
)

;; Emergency pause
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

;; Resume contract
(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

;; title: art-scholarship-dao
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

