;; Weather Protection Monitor Contract
;; Maintain glass covers, roofing, and structural integrity protecting posted information

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-already-exists (err u302))
(define-constant err-invalid-params (err u303))
(define-constant err-unauthorized (err u304))
(define-constant err-maintenance-overdue (err u305))

;; Protection status constants
(define-constant status-excellent "excellent")
(define-constant status-good "good")
(define-constant status-fair "fair")
(define-constant status-poor "poor")
(define-constant status-critical "critical")

;; Data Variables
(define-data-var protection-id-nonce uint u0)
(define-data-var total-protections uint u0)
(define-data-var maintenance-interval uint u1440) ;; Default 1440 blocks (approximately 1 week)
(define-data-var critical-threshold uint u7200) ;; 7200 blocks (approximately 5 weeks)

;; Data Maps
(define-map weather-protections uint {
  board-id: uint,
  protection-type: (string-ascii 50),
  material: (string-ascii 50),
  condition: (string-ascii 20),
  installation-date: uint,
  last-inspection: uint,
  next-maintenance: uint,
  maintenance-cost: uint,
  structural-integrity: uint,
  weather-resistance: uint,
  visibility-score: uint,
  damage-reports: uint,
  maintenance-history: uint
})

(define-map protection-inspectors principal bool)
(define-map inspection-reports uint {
  inspector: principal,
  protection-id: uint,
  condition-score: uint,
  damage-assessment: (string-ascii 300),
  recommendations: (string-ascii 300),
  urgency-level: uint,
  inspection-date: uint,
  photos-hash: (optional (string-ascii 100))
})

(define-map maintenance-records uint {
  protection-id: uint,
  maintainer: principal,
  work-performed: (string-ascii 300),
  parts-replaced: (string-ascii 200),
  cost: uint,
  completion-date: uint,
  next-scheduled: uint
})

(define-map board-protections uint (list 10 uint))
(define-map inspector-reports principal (list 100 uint))
(define-map maintenance-schedule uint (list 50 uint))
(define-map damage-alerts uint (list 20 { reporter: principal, severity: uint, description: (string-ascii 200), timestamp: uint }))

;; Public Functions

;; Install weather protection for bulletin board
(define-public (install-protection
  (board-id uint)
  (protection-type (string-ascii 50))
  (material (string-ascii 50))
  (installation-cost uint))
  (let ((protection-id (+ (var-get protection-id-nonce) u1))
        (next-maintenance (+ stacks-block-height (var-get maintenance-interval))))
    
    (asserts! (> (len protection-type) u0) err-invalid-params)
    (asserts! (> (len material) u0) err-invalid-params)
    
    (map-set weather-protections protection-id {
      board-id: board-id,
      protection-type: protection-type,
      material: material,
      condition: status-excellent,
      installation-date: stacks-block-height,
      last-inspection: stacks-block-height,
      next-maintenance: next-maintenance,
      maintenance-cost: installation-cost,
      structural-integrity: u100,
      weather-resistance: u100,
      visibility-score: u100,
      damage-reports: u0,
      maintenance-history: u1
    })
    
    ;; Update board protections list
    (let ((board-protection-list (default-to (list) (map-get? board-protections board-id))))
      (map-set board-protections board-id (unwrap! (as-max-len? (append board-protection-list protection-id) u10) err-invalid-params)))
    
    ;; Schedule maintenance
    (let ((scheduled-maintenance (default-to (list) (map-get? maintenance-schedule next-maintenance))))
      (map-set maintenance-schedule next-maintenance (unwrap! (as-max-len? (append scheduled-maintenance protection-id) u50) err-invalid-params)))
    
    (var-set protection-id-nonce protection-id)
    (var-set total-protections (+ (var-get total-protections) u1))
    
    (ok protection-id)))

;; Add protection inspector
(define-public (add-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? protection-inspectors inspector)) err-already-exists)
    (map-set protection-inspectors inspector true)
    (ok true)))

;; Remove protection inspector
(define-public (remove-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? protection-inspectors inspector)) err-not-found)
    (map-delete protection-inspectors inspector)
    (ok true)))

;; Conduct inspection
(define-public (conduct-inspection
  (protection-id uint)
  (condition-score uint)
  (damage-assessment (string-ascii 300))
  (recommendations (string-ascii 300))
  (urgency-level uint)
  (photos-hash (optional (string-ascii 100))))
  (let ((protection-data (unwrap! (map-get? weather-protections protection-id) err-not-found)))
    (asserts! (is-some (map-get? protection-inspectors tx-sender)) err-unauthorized)
    (asserts! (<= condition-score u100) err-invalid-params)
    (asserts! (<= urgency-level u5) err-invalid-params)
    
    ;; Create inspection report
    (let ((report-id (+ (var-get protection-id-nonce) u1)))
      (map-set inspection-reports report-id {
        inspector: tx-sender,
        protection-id: protection-id,
        condition-score: condition-score,
        damage-assessment: damage-assessment,
        recommendations: recommendations,
        urgency-level: urgency-level,
        inspection-date: stacks-block-height,
        photos-hash: photos-hash
      })
      
      ;; Update inspector reports list
      (let ((inspector-report-list (default-to (list) (map-get? inspector-reports tx-sender))))
        (map-set inspector-reports tx-sender (unwrap! (as-max-len? (append inspector-report-list report-id) u100) err-invalid-params)))
      
      ;; Update protection condition based on inspection
      (let ((new-condition (get-condition-status condition-score))
            (next-maintenance-blocks (if (<= condition-score u50) 
                                       (/ (var-get maintenance-interval) u2) ;; More frequent maintenance if poor condition
                                       (var-get maintenance-interval))))
        
        (map-set weather-protections protection-id (merge protection-data {
          condition: new-condition,
          last-inspection: stacks-block-height,
          next-maintenance: (+ stacks-block-height next-maintenance-blocks),
          structural-integrity: condition-score,
          weather-resistance: (- condition-score (/ urgency-level u10)),
          visibility-score: (if (> condition-score u80) condition-score (- condition-score u10))
        }))
        
        (ok report-id)))))

;; Report damage
(define-public (report-damage
  (protection-id uint)
  (severity uint)
  (description (string-ascii 200)))
  (let ((protection-data (unwrap! (map-get? weather-protections protection-id) err-not-found)))
    (asserts! (<= severity u10) err-invalid-params)
    (asserts! (> (len description) u0) err-invalid-params)
    
    (let ((current-alerts (default-to (list) (map-get? damage-alerts protection-id)))
          (new-alert { reporter: tx-sender, severity: severity, description: description, timestamp: stacks-block-height }))
      
      (map-set damage-alerts protection-id (unwrap! (as-max-len? (append current-alerts new-alert) u20) err-invalid-params))
      
      ;; Update damage report count
      (map-set weather-protections protection-id (merge protection-data {
        damage-reports: (+ (get damage-reports protection-data) u1)
      }))
      
      (ok true))))

;; Perform maintenance
(define-public (perform-maintenance
  (protection-id uint)
  (work-performed (string-ascii 300))
  (parts-replaced (string-ascii 200))
  (cost uint))
  (let ((protection-data (unwrap! (map-get? weather-protections protection-id) err-not-found)))
    (asserts! (> (len work-performed) u0) err-invalid-params)
    
    ;; Create maintenance record
    (let ((maintenance-id (+ (var-get protection-id-nonce) u1))
          (next-scheduled (+ stacks-block-height (var-get maintenance-interval))))
      
      (map-set maintenance-records maintenance-id {
        protection-id: protection-id,
        maintainer: tx-sender,
        work-performed: work-performed,
        parts-replaced: parts-replaced,
        cost: cost,
        completion-date: stacks-block-height,
        next-scheduled: next-scheduled
      })
      
      ;; Update protection status
      (map-set weather-protections protection-id (merge protection-data {
        condition: status-good,
        last-inspection: stacks-block-height,
        next-maintenance: next-scheduled,
        maintenance-cost: (+ (get maintenance-cost protection-data) cost),
        structural-integrity: u90,
        weather-resistance: u85,
        visibility-score: u90,
        maintenance-history: (+ (get maintenance-history protection-data) u1)
      }))
      
      (ok maintenance-id))))

;; Set maintenance interval
(define-public (set-maintenance-interval (new-interval uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-interval u0) err-invalid-params)
    (var-set maintenance-interval new-interval)
    (ok true)))

;; Read-only Functions

;; Get protection information
(define-read-only (get-protection-info (protection-id uint))
  (map-get? weather-protections protection-id))

;; Get protections by board
(define-read-only (get-board-protections (board-id uint))
  (map-get? board-protections board-id))

;; Get inspection report
(define-read-only (get-inspection-report (report-id uint))
  (map-get? inspection-reports report-id))

;; Get maintenance record
(define-read-only (get-maintenance-record (maintenance-id uint))
  (map-get? maintenance-records maintenance-id))

;; Get damage alerts
(define-read-only (get-damage-alerts (protection-id uint))
  (map-get? damage-alerts protection-id))

;; Check if user is inspector
(define-read-only (is-inspector (user principal))
  (is-some (map-get? protection-inspectors user)))

;; Get inspector reports
(define-read-only (get-inspector-reports (inspector principal))
  (map-get? inspector-reports inspector))

;; Get maintenance schedule
(define-read-only (get-maintenance-schedule (date uint))
  (map-get? maintenance-schedule date))

;; Get total protections
(define-read-only (get-total-protections)
  (var-get total-protections))

;; Get maintenance interval
(define-read-only (get-maintenance-interval)
  (var-get maintenance-interval))

;; Check if maintenance is overdue
(define-read-only (is-maintenance-overdue (protection-id uint))
  (match (map-get? weather-protections protection-id)
    protection-data (> stacks-block-height (get next-maintenance protection-data))
    false))

;; Get protection health score
(define-read-only (get-protection-health-score (protection-id uint))
  (match (map-get? weather-protections protection-id)
    protection-data (
      let ((integrity (get structural-integrity protection-data))
           (resistance (get weather-resistance protection-data))
           (visibility (get visibility-score protection-data)))
        (/ (+ (+ integrity resistance) visibility) u3))
    u0))

;; Private Functions

;; Get condition status based on score
(define-private (get-condition-status (score uint))
  (if (> score u90)
      status-excellent
      (if (> score u70)
          status-good
          (if (> score u50)
              status-fair
              (if (> score u30)
                  status-poor
                  status-critical)))))

;; title: weather-protection-monitor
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

