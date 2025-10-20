(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-risk-score (err u103))
(define-constant err-claim-already-processed (err u104))

(define-map production-assessments
  { assessment-id: uint }
  {
    production-title: (string-utf8 100),
    producer: principal,
    budget: uint,
    shoot-duration: uint,
    location-risk: uint,
    cast-risk: uint,
    equipment-risk: uint,
    weather-risk: uint,
    overall-risk-score: uint,
    assessor: principal,
    completed-at: uint
  }
)

(define-map insurance-policies
  { policy-id: uint }
  {
    assessment-id: uint,
    producer: principal,
    coverage-amount: uint,
    premium: uint,
    deductible: uint,
    policy-type: (string-ascii 30),
    start-date: uint,
    end-date: uint,
    active: bool
  }
)

(define-map insurance-claims
  { claim-id: uint }
  {
    policy-id: uint,
    claimant: principal,
    claim-type: (string-ascii 30),
    claim-amount: uint,
    description: (string-utf8 200),
    status: (string-ascii 20),
    filed-at: uint,
    processed-at: (optional uint)
  }
)

(define-map completion-guarantees
  { guarantee-id: uint }
  {
    production-title: (string-utf8 100),
    producer: principal,
    guaranteed-amount: uint,
    completion-deadline: uint,
    milestone-count: uint,
    milestones-completed: uint,
    guarantee-fee: uint,
    active: bool
  }
)

(define-data-var next-assessment-id uint u1)
(define-data-var next-policy-id uint u1)
(define-data-var next-claim-id uint u1)
(define-data-var next-guarantee-id uint u1)

(define-public (create-risk-assessment (production-title (string-utf8 100)) (producer principal) (budget uint) (shoot-duration uint) (location-risk uint) (cast-risk uint) (equipment-risk uint) (weather-risk uint))
  (let ((assessment-id (var-get next-assessment-id)))
    (if (and (<= location-risk u10) (<= cast-risk u10) (<= equipment-risk u10) (<= weather-risk u10))
      (let ((overall-score (/ (+ location-risk (+ cast-risk (+ equipment-risk weather-risk))) u4)))
        (begin
          (map-set production-assessments
            { assessment-id: assessment-id }
            {
              production-title: production-title,
              producer: producer,
              budget: budget,
              shoot-duration: shoot-duration,
              location-risk: location-risk,
              cast-risk: cast-risk,
              equipment-risk: equipment-risk,
              weather-risk: weather-risk,
              overall-risk-score: overall-score,
              assessor: tx-sender,
              completed-at: stacks-block-height
            }
          )
          (var-set next-assessment-id (+ assessment-id u1))
          (ok assessment-id)
        )
      )
      err-invalid-risk-score
    )
  )
)

(define-public (create-policy (assessment-id uint) (coverage-amount uint) (premium uint) (deductible uint) (policy-type (string-ascii 30)) (duration uint))
  (match (map-get? production-assessments { assessment-id: assessment-id })
    assessment (let ((policy-id (var-get next-policy-id)))
      (begin
        (map-set insurance-policies
          { policy-id: policy-id }
          {
            assessment-id: assessment-id,
            producer: (get producer assessment),
            coverage-amount: coverage-amount,
            premium: premium,
            deductible: deductible,
            policy-type: policy-type,
            start-date: stacks-block-height,
            end-date: (+ stacks-block-height duration),
            active: true
          }
        )
        (var-set next-policy-id (+ policy-id u1))
        (ok policy-id)
      )
    )
    err-not-found
  )
)

(define-public (file-claim (policy-id uint) (claim-type (string-ascii 30)) (claim-amount uint) (description (string-utf8 200)))
  (match (map-get? insurance-policies { policy-id: policy-id })
    policy (if (and (get active policy) (is-eq tx-sender (get producer policy)))
      (let ((claim-id (var-get next-claim-id)))
        (begin
          (map-set insurance-claims
            { claim-id: claim-id }
            {
              policy-id: policy-id,
              claimant: tx-sender,
              claim-type: claim-type,
              claim-amount: claim-amount,
              description: description,
              status: "pending",
              filed-at: stacks-block-height,
              processed-at: none
            }
          )
          (var-set next-claim-id (+ claim-id u1))
          (ok claim-id)
        )
      )
      err-unauthorized
    )
    err-not-found
  )
)

(define-public (process-claim (claim-id uint) (approved bool))
  (match (map-get? insurance-claims { claim-id: claim-id })
    claim (if (and (is-eq tx-sender contract-owner) (is-eq (get status claim) "pending"))
      (begin
        (map-set insurance-claims
          { claim-id: claim-id }
          (merge claim {
            status: (if approved "approved" "denied"),
            processed-at: (some stacks-block-height)
          })
        )
        (ok approved)
      )
      (if (is-eq tx-sender contract-owner)
        err-claim-already-processed
        err-unauthorized
      )
    )
    err-not-found
  )
)

(define-public (create-completion-guarantee (production-title (string-utf8 100)) (producer principal) (guaranteed-amount uint) (completion-deadline uint) (milestone-count uint) (guarantee-fee uint))
  (let ((guarantee-id (var-get next-guarantee-id)))
    (begin
      (map-set completion-guarantees
        { guarantee-id: guarantee-id }
        {
          production-title: production-title,
          producer: producer,
          guaranteed-amount: guaranteed-amount,
          completion-deadline: completion-deadline,
          milestone-count: milestone-count,
          milestones-completed: u0,
          guarantee-fee: guarantee-fee,
          active: true
        }
      )
      (var-set next-guarantee-id (+ guarantee-id u1))
      (ok guarantee-id)
    )
  )
)

(define-public (update-milestone-progress (guarantee-id uint) (milestones-completed uint))
  (match (map-get? completion-guarantees { guarantee-id: guarantee-id })
    guarantee (if (is-eq tx-sender (get producer guarantee))
      (begin
        (map-set completion-guarantees
          { guarantee-id: guarantee-id }
          (merge guarantee { milestones-completed: milestones-completed })
        )
        (ok true)
      )
      err-unauthorized
    )
    err-not-found
  )
)

(define-read-only (get-risk-assessment (assessment-id uint))
  (map-get? production-assessments { assessment-id: assessment-id })
)

(define-read-only (get-policy-details (policy-id uint))
  (map-get? insurance-policies { policy-id: policy-id })
)

(define-read-only (get-claim-details (claim-id uint))
  (map-get? insurance-claims { claim-id: claim-id })
)

(define-read-only (get-guarantee-details (guarantee-id uint))
  (map-get? completion-guarantees { guarantee-id: guarantee-id })
)


;; title: production-coverage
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

