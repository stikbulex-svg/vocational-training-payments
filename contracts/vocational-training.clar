;; Vocational Training Payment System
;; A smart contract for managing vocational training payments with verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-course-full (err u105))
(define-constant err-course-inactive (err u106))
(define-constant err-already-enrolled (err u107))
(define-constant err-not-enrolled (err u108))
(define-constant err-already-verified (err u109))
(define-constant err-payment-failed (err u110))
(define-constant err-refund-failed (err u111))
(define-constant err-invalid-status (err u112))
(define-constant err-course-not-started (err u113))
(define-constant err-insufficient-funds (err u114))

;; Data Variables
(define-data-var course-nonce uint u0)
(define-data-var enrollment-nonce uint u0)
(define-data-var platform-fee-percentage uint u5) ;; 5% platform fee
(define-data-var total-platform-fees uint u0)
(define-data-var contract-paused bool false)

;; Data Maps

;; Course registry
(define-map courses
  { course-id: uint }
  {
    provider: principal,
    title: (string-ascii 100),
    price: uint,
    duration-blocks: uint,
    max-students: uint,
    current-students: uint,
    is-active: bool,
    requires-verification: bool,
    created-at: uint
  }
)

;; Student enrollments
(define-map enrollments
  { enrollment-id: uint }
  {
    course-id: uint,
    student: principal,
    amount-paid: uint,
    enrolled-at: uint,
    completion-deadline: uint,
    is-verified: bool,
    is-completed: bool,
    verified-by: (optional principal),
    verified-at: (optional uint)
  }
)

;; Student-Course enrollment lookup
(define-map student-course-enrollments
  { student: principal, course-id: uint }
  { enrollment-id: uint }
)

;; Course enrollments list
(define-map course-student-list
  { course-id: uint, student: principal }
  { is-enrolled: bool }
)

;; Authorized instructors
(define-map instructors
  { instructor: principal }
  { 
    is-authorized: bool,
    courses-taught: uint,
    verifications-completed: uint,
    authorized-at: uint
  }
)

;; Instructor-Course authorization
(define-map instructor-course-auth
  { instructor: principal, course-id: uint }
  { can-verify: bool }
)

;; Provider statistics
(define-map provider-stats
  { provider: principal }
  {
    total-courses: uint,
    total-students: uint,
    total-earnings: uint
  }
)

;; Student statistics
(define-map student-stats
  { student: principal }
  {
    courses-enrolled: uint,
    courses-completed: uint,
    total-spent: uint
  }
)

;; Escrow balances
(define-map escrow-balances
  { enrollment-id: uint }
  { amount: uint }
)

;; Read-only functions

(define-read-only (get-course (course-id uint))
  (map-get? courses { course-id: course-id })
)

(define-read-only (get-enrollment (enrollment-id uint))
  (map-get? enrollments { enrollment-id: enrollment-id })
)

(define-read-only (get-student-enrollment (student principal) (course-id uint))
  (match (map-get? student-course-enrollments { student: student, course-id: course-id })
    entry (map-get? enrollments { enrollment-id: (get enrollment-id entry) })
    none
  )
)

(define-read-only (is-student-enrolled (student principal) (course-id uint))
  (default-to false
    (get is-enrolled (map-get? course-student-list { course-id: course-id, student: student }))
  )
)

(define-read-only (is-instructor-authorized (instructor principal))
  (default-to false
    (get is-authorized (map-get? instructors { instructor: instructor }))
  )
)

(define-read-only (can-instructor-verify-course (instructor principal) (course-id uint))
  (default-to false
    (get can-verify (map-get? instructor-course-auth { instructor: instructor, course-id: course-id }))
  )
)

(define-read-only (get-provider-stats (provider principal))
  (default-to
    { total-courses: u0, total-students: u0, total-earnings: u0 }
    (map-get? provider-stats { provider: provider })
  )
)

(define-read-only (get-student-stats (student principal))
  (default-to
    { courses-enrolled: u0, courses-completed: u0, total-spent: u0 }
    (map-get? student-stats { student: student })
  )
)

(define-read-only (get-platform-fee-percentage)
  (var-get platform-fee-percentage)
)

(define-read-only (get-total-platform-fees)
  (var-get total-platform-fees)
)

(define-read-only (get-escrow-balance (enrollment-id uint))
  (default-to u0
    (get amount (map-get? escrow-balances { enrollment-id: enrollment-id }))
  )
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

(define-read-only (get-course-nonce)
  (var-get course-nonce)
)

(define-read-only (get-enrollment-nonce)
  (var-get enrollment-nonce)
)

;; Private functions

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u100)
)

(define-private (calculate-provider-payment (amount uint))
  (- amount (calculate-platform-fee amount))
)

;; Public functions

;; Admin: Authorize instructor
(define-public (authorize-instructor (instructor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (var-get contract-paused)) err-invalid-status)
    (ok (map-set instructors
      { instructor: instructor }
      {
        is-authorized: true,
        courses-taught: u0,
        verifications-completed: u0,
        authorized-at: stacks-block-height
      }
    ))
  )
)

;; Admin: Revoke instructor authorization
(define-public (revoke-instructor (instructor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? instructors { instructor: instructor })
      entry (ok (map-set instructors
        { instructor: instructor }
        (merge entry { is-authorized: false })
      ))
      err-not-found
    )
  )
)

;; Admin: Set platform fee
(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u20) err-invalid-amount) ;; Max 20% fee
    (ok (var-set platform-fee-percentage new-fee))
  )
)

;; Admin: Pause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set contract-paused true))
  )
)

;; Admin: Unpause contract
(define-public (unpause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set contract-paused false))
  )
)

;; Admin: Withdraw platform fees
(define-public (withdraw-platform-fees (recipient principal))
  (let
    (
      (fees (var-get total-platform-fees))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> fees u0) err-invalid-amount)
    (match (as-contract (stx-transfer? fees tx-sender recipient))
      success (begin
        (var-set total-platform-fees u0)
        (ok fees)
      )
      error err-payment-failed
    )
  )
)

;; Provider: Register a new course
(define-public (register-course
    (title (string-ascii 100))
    (price uint)
    (duration-blocks uint)
    (max-students uint)
  )
  (let
    (
      (new-course-id (+ (var-get course-nonce) u1))
    )
    (asserts! (not (var-get contract-paused)) err-invalid-status)
    (asserts! (> price u0) err-invalid-amount)
    (asserts! (> duration-blocks u0) err-invalid-amount)
    (asserts! (> max-students u0) err-invalid-amount)
    
    (map-set courses
      { course-id: new-course-id }
      {
        provider: tx-sender,
        title: title,
        price: price,
        duration-blocks: duration-blocks,
        max-students: max-students,
        current-students: u0,
        is-active: true,
        requires-verification: true,
        created-at: stacks-block-height
      }
    )
    
    (map-set provider-stats
      { provider: tx-sender }
      (let
        (
          (current-stats (get-provider-stats tx-sender))
        )
        {
          total-courses: (+ (get total-courses current-stats) u1),
          total-students: (get total-students current-stats),
          total-earnings: (get total-earnings current-stats)
        }
      )
    )
    
    (var-set course-nonce new-course-id)
    (ok new-course-id)
  )
)

;; Provider: Update course status
(define-public (update-course-status (course-id uint) (is-active bool))
  (match (map-get? courses { course-id: course-id })
    course
    (begin
      (asserts! (is-eq tx-sender (get provider course)) err-unauthorized)
      (ok (map-set courses
        { course-id: course-id }
        (merge course { is-active: is-active })
      ))
    )
    err-not-found
  )
)

;; Provider: Assign instructor to course
(define-public (assign-instructor-to-course (instructor principal) (course-id uint))
  (match (map-get? courses { course-id: course-id })
    course
    (begin
      (asserts! (is-eq tx-sender (get provider course)) err-unauthorized)
      (asserts! (is-instructor-authorized instructor) err-unauthorized)
      (ok (map-set instructor-course-auth
        { instructor: instructor, course-id: course-id }
        { can-verify: true }
      ))
    )
    err-not-found
  )
)

;; Student: Enroll in course
(define-public (enroll-in-course (course-id uint))
  (let
    (
      (course (unwrap! (map-get? courses { course-id: course-id }) err-not-found))
      (price (get price course))
      (new-enrollment-id (+ (var-get enrollment-nonce) u1))
      (deadline (+ stacks-block-height (get duration-blocks course)))
    )
    (asserts! (not (var-get contract-paused)) err-invalid-status)
    (asserts! (get is-active course) err-course-inactive)
    (asserts! (< (get current-students course) (get max-students course)) err-course-full)
    (asserts! (not (is-student-enrolled tx-sender course-id)) err-already-enrolled)
    
    ;; Transfer payment to contract
    (unwrap! (stx-transfer? price tx-sender (as-contract tx-sender)) err-payment-failed)
    
    ;; Create enrollment record
    (map-set enrollments
      { enrollment-id: new-enrollment-id }
      {
        course-id: course-id,
        student: tx-sender,
        amount-paid: price,
        enrolled-at: stacks-block-height,
        completion-deadline: deadline,
        is-verified: false,
        is-completed: false,
        verified-by: none,
        verified-at: none
      }
    )
    
    ;; Update lookup maps
    (map-set student-course-enrollments
      { student: tx-sender, course-id: course-id }
      { enrollment-id: new-enrollment-id }
    )
    
    (map-set course-student-list
      { course-id: course-id, student: tx-sender }
      { is-enrolled: true }
    )
    
    ;; Store in escrow
    (map-set escrow-balances
      { enrollment-id: new-enrollment-id }
      { amount: price }
    )
    
    ;; Update course student count
    (map-set courses
      { course-id: course-id }
      (merge course { current-students: (+ (get current-students course) u1) })
    )
    
    ;; Update student stats
    (map-set student-stats
      { student: tx-sender }
      (let
        (
          (current-stats (get-student-stats tx-sender))
        )
        {
          courses-enrolled: (+ (get courses-enrolled current-stats) u1),
          courses-completed: (get courses-completed current-stats),
          total-spent: (+ (get total-spent current-stats) price)
        }
      )
    )
    
    ;; Update provider stats
    (map-set provider-stats
      { provider: (get provider course) }
      (let
        (
          (current-stats (get-provider-stats (get provider course)))
        )
        {
          total-courses: (get total-courses current-stats),
          total-students: (+ (get total-students current-stats) u1),
          total-earnings: (get total-earnings current-stats)
        }
      )
    )
    
    (var-set enrollment-nonce new-enrollment-id)
    (ok new-enrollment-id)
  )
)

;; Instructor: Verify course completion
(define-public (verify-completion (enrollment-id uint))
  (let
    (
      (enrollment (unwrap! (map-get? enrollments { enrollment-id: enrollment-id }) err-not-found))
      (course-id (get course-id enrollment))
      (course (unwrap! (map-get? courses { course-id: course-id }) err-not-found))
      (student (get student enrollment))
      (escrow-amount (get-escrow-balance enrollment-id))
      (platform-fee (calculate-platform-fee escrow-amount))
      (provider-payment (calculate-provider-payment escrow-amount))
    )
    (asserts! (not (var-get contract-paused)) err-invalid-status)
    (asserts! (can-instructor-verify-course tx-sender course-id) err-unauthorized)
    (asserts! (not (get is-verified enrollment)) err-already-verified)
    (asserts! (> escrow-amount u0) err-insufficient-funds)
    
    ;; Update enrollment status
    (map-set enrollments
      { enrollment-id: enrollment-id }
      (merge enrollment {
        is-verified: true,
        is-completed: true,
        verified-by: (some tx-sender),
        verified-at: (some stacks-block-height)
      })
    )
    
    ;; Release payment to provider
    (unwrap! (as-contract (stx-transfer? provider-payment tx-sender (get provider course))) err-payment-failed)
    
    ;; Keep platform fee in contract
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    
    ;; Clear escrow
    (map-delete escrow-balances { enrollment-id: enrollment-id })
    
    ;; Update student stats
    (map-set student-stats
      { student: student }
      (let
        (
          (current-stats (get-student-stats student))
        )
        {
          courses-enrolled: (get courses-enrolled current-stats),
          courses-completed: (+ (get courses-completed current-stats) u1),
          total-spent: (get total-spent current-stats)
        }
      )
    )
    
    ;; Update provider earnings
    (map-set provider-stats
      { provider: (get provider course) }
      (let
        (
          (current-stats (get-provider-stats (get provider course)))
        )
        {
          total-courses: (get total-courses current-stats),
          total-students: (get total-students current-stats),
          total-earnings: (+ (get total-earnings current-stats) provider-payment)
        }
      )
    )
    
    ;; Update instructor stats
    (map-set instructors
      { instructor: tx-sender }
      (let
        (
          (instructor-data (unwrap! (map-get? instructors { instructor: tx-sender }) err-not-found))
        )
        (merge instructor-data {
          verifications-completed: (+ (get verifications-completed instructor-data) u1)
        })
      )
    )
    
    (ok true)
  )
)

;; Student: Request refund (if not verified and past deadline)
(define-public (request-refund (enrollment-id uint))
  (let
    (
      (enrollment (unwrap! (map-get? enrollments { enrollment-id: enrollment-id }) err-not-found))
      (escrow-amount (get-escrow-balance enrollment-id))
    )
    (asserts! (is-eq tx-sender (get student enrollment)) err-unauthorized)
    (asserts! (not (get is-verified enrollment)) err-already-verified)
    (asserts! (>= stacks-block-height (get completion-deadline enrollment)) err-invalid-status)
    (asserts! (> escrow-amount u0) err-insufficient-funds)
    
    ;; Refund student
    (unwrap! (as-contract (stx-transfer? escrow-amount tx-sender (get student enrollment))) err-refund-failed)
    
    ;; Clear escrow
    (map-delete escrow-balances { enrollment-id: enrollment-id })
    
    ;; Update enrollment
    (map-set enrollments
      { enrollment-id: enrollment-id }
      (merge enrollment { is-completed: false })
    )
    
    (ok escrow-amount)
  )
)

;; title: vocational-training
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

