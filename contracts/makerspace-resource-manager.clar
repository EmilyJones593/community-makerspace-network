;; Makerspace Resource Manager
;; Manages equipment, projects, workshops, and community collaboration

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-booked (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-not-certified (err u105))

;; Data Variables
(define-data-var equipment-counter uint u0)
(define-data-var project-counter uint u0)
(define-data-var workshop-counter uint u0)
(define-data-var booking-counter uint u0)

;; Equipment Inventory
(define-map equipment
    uint
    {
        name: (string-ascii 100),
        category: (string-ascii 50),
        status: (string-ascii 20),
        requires-certification: bool,
        hourly-rate: uint,
        maintenance-due: uint,
        added-by: principal,
        added-at: uint
    }
)

;; Equipment Bookings
(define-map equipment-bookings
    uint
    {
        equipment-id: uint,
        user: principal,
        start-time: uint,
        end-time: uint,
        status: (string-ascii 20),
        purpose: (string-ascii 200),
        created-at: uint
    }
)

;; Projects
(define-map projects
    uint
    {
        title: (string-ascii 200),
        creator: principal,
        description: (string-utf8 500),
        status: (string-ascii 20),
        team-size: uint,
        completion-percent: uint,
        workspace-allocated: bool,
        created-at: uint
    }
)

;; Project Teams
(define-map project-teams
    { project-id: uint, member: principal }
    {
        role: (string-ascii 50),
        joined-at: uint,
        contribution-hours: uint,
        active: bool
    }
)

;; Workshops
(define-map workshops
    uint
    {
        title: (string-ascii 200),
        instructor: principal,
        skill-taught: (string-ascii 100),
        date: uint,
        capacity: uint,
        enrolled: uint,
        certification-granted: bool,
        status: (string-ascii 20),
        created-at: uint
    }
)

;; Workshop Enrollments
(define-map workshop-enrollments
    { workshop-id: uint, student: principal }
    {
        enrolled-at: uint,
        completed: bool,
        certificate-issued: bool
    }
)

;; Member Certifications
(define-map member-certifications
    { member: principal, equipment-id: uint }
    {
        certified-at: uint,
        expires-at: uint,
        instructor: principal
    }
)

;; Member Skills
(define-map member-skills
    principal
    {
        workshops-completed: uint,
        projects-participated: uint,
        equipment-certified: uint,
        total-hours: uint,
        reputation: uint
    }
)

;; Admins
(define-map admins principal bool)

;; Public Functions

;; Equipment Management
(define-public (add-equipment
    (name (string-ascii 100))
    (category (string-ascii 50))
    (requires-certification bool)
    (hourly-rate uint))
    (let
        ((equipment-id (+ (var-get equipment-counter) u1)))
        (asserts! (is-admin tx-sender) err-unauthorized)
        (asserts! (> (len name) u0) err-invalid-input)
        (map-set equipment equipment-id {
            name: name,
            category: category,
            status: "available",
            requires-certification: requires-certification,
            hourly-rate: hourly-rate,
            maintenance-due: (+ stacks-block-height u52560),
            added-by: tx-sender,
            added-at: stacks-block-height
        })
        (var-set equipment-counter equipment-id)
        (ok equipment-id)
    )
)

(define-public (book-equipment
    (equipment-id uint)
    (start-time uint)
    (end-time uint)
    (purpose (string-ascii 200)))
    (let
        ((booking-id (+ (var-get booking-counter) u1))
         (equip (unwrap! (map-get? equipment equipment-id) err-not-found)))
        (asserts! (> end-time start-time) err-invalid-input)
        (asserts! (is-eq (get status equip) "available") err-already-booked)
        (asserts! (or (not (get requires-certification equip))
                      (is-certified tx-sender equipment-id)) err-not-certified)
        (map-set equipment-bookings booking-id {
            equipment-id: equipment-id,
            user: tx-sender,
            start-time: start-time,
            end-time: end-time,
            status: "confirmed",
            purpose: purpose,
            created-at: stacks-block-height
        })
        (map-set equipment equipment-id 
            (merge equip { status: "booked" }))
        (var-set booking-counter booking-id)
        (ok booking-id)
    )
)

(define-public (complete-booking (booking-id uint))
    (let
        ((booking (unwrap! (map-get? equipment-bookings booking-id) err-not-found))
         (equip (unwrap! (map-get? equipment (get equipment-id booking)) err-not-found)))
        (asserts! (is-eq (get user booking) tx-sender) err-unauthorized)
        (map-set equipment-bookings booking-id 
            (merge booking { status: "completed" }))
        (map-set equipment (get equipment-id booking)
            (merge equip { status: "available" }))
        (ok true)
    )
)

(define-public (update-equipment-status 
    (equipment-id uint)
    (new-status (string-ascii 20)))
    (let
        ((equip (unwrap! (map-get? equipment equipment-id) err-not-found)))
        (asserts! (is-admin tx-sender) err-unauthorized)
        (map-set equipment equipment-id 
            (merge equip { status: new-status }))
        (ok true)
    )
)

;; Project Management
(define-public (create-project
    (title (string-ascii 200))
    (description (string-utf8 500)))
    (let
        ((project-id (+ (var-get project-counter) u1)))
        (asserts! (> (len title) u0) err-invalid-input)
        (map-set projects project-id {
            title: title,
            creator: tx-sender,
            description: description,
            status: "planning",
            team-size: u1,
            completion-percent: u0,
            workspace-allocated: false,
            created-at: stacks-block-height
        })
        (map-set project-teams { project-id: project-id, member: tx-sender }
            {
                role: "creator",
                joined-at: stacks-block-height,
                contribution-hours: u0,
                active: true
            })
        (var-set project-counter project-id)
        (update-member-projects tx-sender)
        (ok project-id)
    )
)

(define-public (join-project (project-id uint) (role (string-ascii 50)))
    (let
        ((project (unwrap! (map-get? projects project-id) err-not-found))
         (existing (map-get? project-teams { project-id: project-id, member: tx-sender })))
        (asserts! (is-none existing) err-already-booked)
        (asserts! (is-eq (get status project) "active") err-invalid-input)
        (map-set project-teams { project-id: project-id, member: tx-sender }
            {
                role: role,
                joined-at: stacks-block-height,
                contribution-hours: u0,
                active: true
            })
        (map-set projects project-id 
            (merge project { team-size: (+ (get team-size project) u1) }))
        (update-member-projects tx-sender)
        (ok true)
    )
)

(define-public (update-project-progress 
    (project-id uint)
    (completion-percent uint))
    (let
        ((project (unwrap! (map-get? projects project-id) err-not-found)))
        (asserts! (is-eq (get creator project) tx-sender) err-unauthorized)
        (asserts! (<= completion-percent u100) err-invalid-input)
        (map-set projects project-id 
            (merge project { completion-percent: completion-percent }))
        (ok true)
    )
)

(define-public (update-project-status 
    (project-id uint)
    (new-status (string-ascii 20)))
    (let
        ((project (unwrap! (map-get? projects project-id) err-not-found)))
        (asserts! (is-eq (get creator project) tx-sender) err-unauthorized)
        (map-set projects project-id 
            (merge project { status: new-status }))
        (ok true)
    )
)

;; Workshop Management
(define-public (create-workshop
    (title (string-ascii 200))
    (skill-taught (string-ascii 100))
    (date uint)
    (capacity uint)
    (certification-granted bool))
    (let
        ((workshop-id (+ (var-get workshop-counter) u1)))
        (asserts! (> (len title) u0) err-invalid-input)
        (map-set workshops workshop-id {
            title: title,
            instructor: tx-sender,
            skill-taught: skill-taught,
            date: date,
            capacity: capacity,
            enrolled: u0,
            certification-granted: certification-granted,
            status: "scheduled",
            created-at: stacks-block-height
        })
        (var-set workshop-counter workshop-id)
        (ok workshop-id)
    )
)

(define-public (enroll-in-workshop (workshop-id uint))
    (let
        ((workshop (unwrap! (map-get? workshops workshop-id) err-not-found))
         (existing (map-get? workshop-enrollments { workshop-id: workshop-id, student: tx-sender })))
        (asserts! (is-none existing) err-already-booked)
        (asserts! (< (get enrolled workshop) (get capacity workshop)) err-already-booked)
        (map-set workshop-enrollments { workshop-id: workshop-id, student: tx-sender }
            {
                enrolled-at: stacks-block-height,
                completed: false,
                certificate-issued: false
            })
        (map-set workshops workshop-id 
            (merge workshop { enrolled: (+ (get enrolled workshop) u1) }))
        (ok true)
    )
)

(define-public (complete-workshop-student 
    (workshop-id uint)
    (student principal))
    (let
        ((workshop (unwrap! (map-get? workshops workshop-id) err-not-found))
         (enrollment (unwrap! (map-get? workshop-enrollments { workshop-id: workshop-id, student: student }) err-not-found)))
        (asserts! (is-eq (get instructor workshop) tx-sender) err-unauthorized)
        (map-set workshop-enrollments { workshop-id: workshop-id, student: student }
            (merge enrollment { completed: true, certificate-issued: (get certification-granted workshop) }))
        (update-member-workshops-completed student)
        (ok true)
    )
)

;; Certification Management
(define-public (grant-certification
    (member principal)
    (equipment-id uint)
    (validity-blocks uint))
    (begin
        (asserts! (is-admin tx-sender) err-unauthorized)
        (map-set member-certifications { member: member, equipment-id: equipment-id }
            {
                certified-at: stacks-block-height,
                expires-at: (+ stacks-block-height validity-blocks),
                instructor: tx-sender
            })
        (update-member-certifications member)
        (ok true)
    )
)

;; Admin Functions
(define-public (add-admin (admin principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set admins admin true)
        (ok true)
    )
)

;; Read-Only Functions
(define-read-only (get-equipment (equipment-id uint))
    (map-get? equipment equipment-id)
)

(define-read-only (get-booking (booking-id uint))
    (map-get? equipment-bookings booking-id)
)

(define-read-only (get-project (project-id uint))
    (map-get? projects project-id)
)

(define-read-only (get-workshop (workshop-id uint))
    (map-get? workshops workshop-id)
)

(define-read-only (get-member-skills (member principal))
    (default-to 
        { workshops-completed: u0, projects-participated: u0, equipment-certified: u0, total-hours: u0, reputation: u0 }
        (map-get? member-skills member))
)

(define-read-only (is-certified (member principal) (equipment-id uint))
    (match (map-get? member-certifications { member: member, equipment-id: equipment-id })
        cert (< stacks-block-height (get expires-at cert))
        false
    )
)

(define-read-only (is-admin (user principal))
    (default-to false (map-get? admins user))
)

(define-read-only (get-equipment-count)
    (var-get equipment-counter)
)

(define-read-only (get-project-count)
    (var-get project-counter)
)

(define-read-only (get-workshop-count)
    (var-get workshop-counter)
)

;; Private Functions
(define-private (update-member-projects (member principal))
    (let
        ((skills (get-member-skills member)))
        (map-set member-skills member 
            (merge skills { 
                projects-participated: (+ (get projects-participated skills) u1),
                reputation: (+ (get reputation skills) u5)
            }))
    )
)

(define-private (update-member-workshops-completed (member principal))
    (let
        ((skills (get-member-skills member)))
        (map-set member-skills member 
            (merge skills { 
                workshops-completed: (+ (get workshops-completed skills) u1),
                reputation: (+ (get reputation skills) u10)
            }))
    )
)

(define-private (update-member-certifications (member principal))
    (let
        ((skills (get-member-skills member)))
        (map-set member-skills member 
            (merge skills { 
                equipment-certified: (+ (get equipment-certified skills) u1),
                reputation: (+ (get reputation skills) u15)
            }))
    )
)

;; Initialize contract owner as admin
(map-set admins contract-owner true)
