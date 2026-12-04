# DEFINE THE KATA RuntimeClass
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: kata-qemu
handler: kata-qemu

---
# SERVICE FOR MAIN DEPLOYMENT
apiVersion: v1
kind: Service
metadata:
  name: main-service
spec:
  selector:
    app: main
  ports:
  - port: 80
    targetPort: 8000

---
# SERVICE FOR DASHPUSHER DEPLOYMENT
apiVersion: v1
kind: Service
metadata:
  name: dashpusher-service
spec:
  selector:
    app: dashpusher
  ports:
  - port: 80
    targetPort: 8000

---
# INGRESS TO EXPOSE THE SERVICE
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: main-ingress
  annotations:
    # nginx.ingress.kubernetes.io/rewrite-target: /$2
spec:
  rules:
  - http:
      paths:
      - path: /main
        pathType: Prefix
        backend:
          service:
            name: main-service
            port:
              number: 80
      - path: /dashpusher
        pathType: Prefix
        backend:
          service:
            name: dashpusher-service
            port:
              number: 80

---
# main service
apiVersion: apps/v1
kind: Deployment
metadata:
  name: main-deployment
  labels:
    app: main
spec:
  replicas: 1
  selector:
    matchLabels:
      app: main
  template:
    metadata:
      labels:
        app: main
    spec:
      imagePullSecrets:
      - name: gar-secret
      containers:
      - name: main-container
        image: ${artifact_registry_url}/tradeforces-main:1.1
        imagePullPolicy: Always
        ports:
        - containerPort: 8000
        envFrom:
        - configMapRef:
            name: app-env

---
# dashpusher service
apiVersion: apps/v1
kind: Deployment
metadata:
  name: dashpusher-deployment
  labels:
    app: dashpusher
spec:
  replicas: 1
  selector:
    matchLabels:
      app: dashpusher
  template:
    metadata:
      labels:
        app: dashpusher
    spec:
      imagePullSecrets:
      - name: gar-secret
      containers:
      - name: dashpusher-container
        image: ${artifact_registry_url}/tradeforces-dashpusher:1.1
        imagePullPolicy: Always
        ports:
        - containerPort: 8000
        - containerPort: 6379
        envFrom:
        - configMapRef:
            name: app-env

---
# vmcreator RBAC
apiVersion: v1
kind: ServiceAccount
metadata:
  name: vmcreator-sa
  namespace: default

---
# Role (namespace-scoped — vmcreator only touches the default namespace)
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: vmcreator-role
  namespace: default
rules:
  - apiGroups: [""]
    resources: ["pods", "services"]
    verbs: ["create", "get", "list", "watch"]
  - apiGroups: ["apps"]
    resources: ["deployments"]
    verbs: ["create", "get", "list", "watch"]

---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: vmcreator-rolebinding
  namespace: default
subjects:
  - kind: ServiceAccount
    name: vmcreator-sa
    namespace: default
roleRef:
  kind: Role
  name: vmcreator-role
  apiGroup: rbac.authorization.k8s.io

---
# vm_creator service
apiVersion: apps/v1
kind: Deployment
metadata:
  name: vmcreator-deployment
  labels:
    app: vm_creator
spec:
  replicas: 1
  selector:
    matchLabels:
      app: vm_creator
  template:
    metadata:
      labels:
        app: vm_creator
    spec:
      serviceAccountName: vmcreator-sa
      imagePullSecrets:
      - name: gar-secret
      containers:
      - name: vmcreator-container
        image: ${artifact_registry_url}/tradeforces-vmcreator:1.1
        imagePullPolicy: Always
        envFrom:
        - configMapRef:
            name: app-env

---
# Pranjal's Loadgen
apiVersion: v1
kind: ServiceAccount
metadata:
  name: benchmark-controller

---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: benchmark-controller
rules:
  - apiGroups: [""]
    resources: ["nodes"]
    verbs: ["get", "list", "watch"]
  - apiGroups: [""]
    resources: ["pods"]
    verbs: ["get", "list", "watch", "create", "delete"]
  - apiGroups: ["batch"]
    resources: ["jobs"]
    verbs: ["get", "list", "watch", "create", "delete"]
  - apiGroups: ["apps"]
    resources: ["deployments"]
    verbs: ["get", "list", "watch", "create", "delete"]
  - apiGroups: [""]
    resources: ["services"]
    verbs: ["get", "list", "watch", "create", "delete"]

---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: benchmark-controller
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: benchmark-controller
subjects:
  - kind: ServiceAccount
    name: benchmark-controller
    namespace: default

---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: benchmark-controller
spec:
  replicas: 1
  selector:
    matchLabels:
      app: benchmark-controller
  template:
    metadata:
      labels:
        app: benchmark-controller
    spec:
      imagePullSecrets:
      - name: gar-secret
      serviceAccountName: benchmark-controller
      containers:
        - name: benchmark-controller
          image: ${artifact_registry_url}/tradeforces-benchmark-controller:1.1
          imagePullPolicy: Always
          env:
            - name: CONTROLLER_POD_IP
              valueFrom:
                fieldRef:
                  fieldPath: status.podIP
            - name: LISTEN_ADDR
              value: ":8080"
            - name: CONTROLLER_URL
              value: "http://benchmark-controller:8080"
            - name: RUNNER_PODS
              value: "3"
            - name: BOTS_PER_POD
              value: "100"
            - name: SCHEDULER_TICK_MS
              value: "20"
            - name: START_DELAY_MS
              value: "5000"
            - name: RUNNER_MODE
              value: "image"
            - name: RUNNER_IMAGE
              value: "${artifact_registry_url}/tradeforces-bot-runner:1.1"
            - name: PHASES_JSON
              value: '[{"name":"steady","duration_seconds":10,"active_bots":100,"rps":500},
                       {"name":"steady","duration_seconds":10,"active_bots":100,"rps":1200},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":3500},
                       {"name":"steady","duration_seconds":10,"active_bots":100,"rps":7000},
                       {"name":"steady","duration_seconds":10,"active_bots":100,"rps":10000},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":14000},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":20000},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":30000},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":36000},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":45000},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":60000},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":65000},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":40000},
                       {"name":"steady","duration_seconds":20,"active_bots":100,"rps":20000},
                       {"name":"steady","duration_seconds":5,"active_bots":100,"rps":0}]'
            - name: RUNNER_CPU_REQUEST
              value: "500m"
            - name: RUNNER_MEMORY_REQUEST
              value: "256Mi"
            - name: RUNNER_CPU_LIMIT
              value: "1"
            - name: RUNNER_MEMORY_LIMIT
              value: "768Mi"
          ports:
            - containerPort: 8080
          envFrom:
          - configMapRef:
              name: app-env
          resources:
            requests:
              cpu: "250m"
              memory: "256Mi"
            limits:
              cpu: "1"
              memory: "768Mi"

---
apiVersion: v1
kind: Service
metadata:
  name: benchmark-controller
spec:
  selector:
    app: benchmark-controller
  ports:
    - name: http
      port: 8080
      targetPort: 8080
