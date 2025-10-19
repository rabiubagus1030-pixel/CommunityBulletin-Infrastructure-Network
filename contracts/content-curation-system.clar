;; Content Curation System Contract
;; Moderate posted content, remove outdated materials, and ensure appropriate community messaging

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-params (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-content-rejected (err u205))
(define-constant err-expired-content (err u206))

;; Content status constants
(define-constant status-pending "pending")
(define-constant status-approved "approved")
(define-constant status-rejected "rejected")
(define-constant status-expired "expired")
(define-constant status-archived "archived")

;; Data Variables
(define-data-var content-id-nonce uint u0)
(define-data-var total-content uint u0)
(define-data-var moderation-threshold uint u3)

;; Data Maps
(define-map content-posts uint {
  board-id: uint,
  author: principal,
  title: (string-ascii 100),
  content: (string-ascii 500),
  category: (string-ascii 50),
  status: (string-ascii 20),
  expiration-block: uint,
  created-at: uint,
  updated-at: uint,
  moderator-votes: uint,
  approval-votes: uint,
  rejection-votes: uint
})

(define-map content-moderators principal bool)
(define-map moderator-votes { content-id: uint, moderator: principal } { vote: (string-ascii 20), timestamp: uint })
(define-map board-content uint (list 100 uint))
(define-map author-content principal (list 50 uint))
(define-map category-content (string-ascii 50) (list 200 uint))
(define-map content-reports uint (list 20 { reporter: principal, reason: (string-ascii 200), timestamp: uint }))

;; Public Functions

;; Submit content for bulletin board
(define-public (submit-content 
  (board-id uint)
  (title (string-ascii 100))
  (content (string-ascii 500))
  (category (string-ascii 50))
  (expiration-blocks uint))
  (let ((content-id (+ (var-get content-id-nonce) u1))
        (expiration-block (+ stacks-block-height expiration-blocks)))
    
    (asserts! (> (len title) u0) err-invalid-params)
    (asserts! (> (len content) u0) err-invalid-params)
    (asserts! (> (len category) u0) err-invalid-params)
    (asserts! (> expiration-blocks u0) err-invalid-params)
    
    (map-set content-posts content-id {
      board-id: board-id,
      author: tx-sender,
      title: title,
      content: content,
      category: category,
      status: status-pending,
      expiration-block: expiration-block,
      created-at: stacks-block-height,
      updated-at: stacks-block-height,
      moderator-votes: u0,
      approval-votes: u0,
      rejection-votes: u0
    })
    
    ;; Update board content list
    (let ((board-posts (default-to (list) (map-get? board-content board-id))))
      (map-set board-content board-id (unwrap! (as-max-len? (append board-posts content-id) u100) err-invalid-params)))
    
    ;; Update author content list
    (let ((author-posts (default-to (list) (map-get? author-content tx-sender))))
      (map-set author-content tx-sender (unwrap! (as-max-len? (append author-posts content-id) u50) err-invalid-params)))
    
    ;; Update category index
    (let ((category-posts (default-to (list) (map-get? category-content category))))
      (map-set category-content category (unwrap! (as-max-len? (append category-posts content-id) u200) err-invalid-params)))
    
    (var-set content-id-nonce content-id)
    (var-set total-content (+ (var-get total-content) u1))
    
    (ok content-id)))

;; Add content moderator
(define-public (add-moderator (moderator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? content-moderators moderator)) err-already-exists)
    (map-set content-moderators moderator true)
    (ok true)))

;; Remove content moderator
(define-public (remove-moderator (moderator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? content-moderators moderator)) err-not-found)
    (map-delete content-moderators moderator)
    (ok true)))

;; Vote on content (moderator only)
(define-public (vote-on-content (content-id uint) (vote-type (string-ascii 20)))
  (let ((content-data (unwrap! (map-get? content-posts content-id) err-not-found)))
    (asserts! (is-some (map-get? content-moderators tx-sender)) err-unauthorized)
    (asserts! (is-eq (get status content-data) status-pending) err-invalid-params)
    (asserts! (< stacks-block-height (get expiration-block content-data)) err-expired-content)
    
    ;; Check if moderator already voted
    (asserts! (is-none (map-get? moderator-votes { content-id: content-id, moderator: tx-sender })) err-already-exists)
    
    ;; Record the vote
    (map-set moderator-votes { content-id: content-id, moderator: tx-sender } {
      vote: vote-type,
      timestamp: stacks-block-height
    })
    
    ;; Update vote counts
    (let ((new-moderator-votes (+ (get moderator-votes content-data) u1))
          (new-approval-votes (if (is-eq vote-type "approve") (+ (get approval-votes content-data) u1) (get approval-votes content-data)))
          (new-rejection-votes (if (is-eq vote-type "reject") (+ (get rejection-votes content-data) u1) (get rejection-votes content-data))))
      
      ;; Determine if content should be approved or rejected
      (let ((new-status (if (>= new-approval-votes (var-get moderation-threshold))
                           status-approved
                           (if (>= new-rejection-votes (var-get moderation-threshold))
                               status-rejected
                               status-pending))))
        
        (map-set content-posts content-id (merge content-data {
          moderator-votes: new-moderator-votes,
          approval-votes: new-approval-votes,
          rejection-votes: new-rejection-votes,
          status: new-status,
          updated-at: stacks-block-height
        }))
        
        (ok new-status)))))

;; Report inappropriate content
(define-public (report-content (content-id uint) (reason (string-ascii 200)))
  (let ((content-data (unwrap! (map-get? content-posts content-id) err-not-found)))
    (asserts! (> (len reason) u0) err-invalid-params)
    
    (let ((current-reports (default-to (list) (map-get? content-reports content-id)))
          (new-report { reporter: tx-sender, reason: reason, timestamp: stacks-block-height }))
      
      (map-set content-reports content-id (unwrap! (as-max-len? (append current-reports new-report) u20) err-invalid-params))
      
      (ok true))))

;; Archive expired content
(define-public (archive-expired-content (content-id uint))
  (let ((content-data (unwrap! (map-get? content-posts content-id) err-not-found)))
    (asserts! (>= stacks-block-height (get expiration-block content-data)) err-invalid-params)
    
    (map-set content-posts content-id (merge content-data {
      status: status-expired,
      updated-at: stacks-block-height
    }))
    
    (ok true)))

;; Update moderation threshold
(define-public (set-moderation-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-threshold u0) err-invalid-params)
    (var-set moderation-threshold new-threshold)
    (ok true)))

;; Remove content (moderator or owner only)
(define-public (remove-content (content-id uint))
  (let ((content-data (unwrap! (map-get? content-posts content-id) err-not-found)))
    (asserts! (or (is-eq tx-sender contract-owner)
                  (is-some (map-get? content-moderators tx-sender))
                  (is-eq tx-sender (get author content-data))) err-unauthorized)
    
    (map-set content-posts content-id (merge content-data {
      status: status-archived,
      updated-at: stacks-block-height
    }))
    
    (ok true)))

;; Read-only Functions

;; Get content information
(define-read-only (get-content-info (content-id uint))
  (map-get? content-posts content-id))

;; Get content by board
(define-read-only (get-board-content (board-id uint))
  (map-get? board-content board-id))

;; Get content by author
(define-read-only (get-author-content (author principal))
  (map-get? author-content author))

;; Get content by category
(define-read-only (get-category-content (category (string-ascii 50)))
  (map-get? category-content category))

;; Check if user is moderator
(define-read-only (is-moderator (user principal))
  (is-some (map-get? content-moderators user)))

;; Get moderator vote
(define-read-only (get-moderator-vote (content-id uint) (moderator principal))
  (map-get? moderator-votes { content-id: content-id, moderator: moderator }))

;; Get content reports
(define-read-only (get-content-reports (content-id uint))
  (map-get? content-reports content-id))

;; Get total content count
(define-read-only (get-total-content)
  (var-get total-content))

;; Get moderation threshold
(define-read-only (get-moderation-threshold)
  (var-get moderation-threshold))

;; Get next content ID
(define-read-only (get-next-content-id)
  (+ (var-get content-id-nonce) u1))

;; Check if content is expired
(define-read-only (is-content-expired (content-id uint))
  (match (map-get? content-posts content-id)
    content-data (>= stacks-block-height (get expiration-block content-data))
    false))

;; title: content-curation-system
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

