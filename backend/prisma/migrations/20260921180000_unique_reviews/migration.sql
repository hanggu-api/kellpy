CREATE UNIQUE INDEX "Review_serviceRequestId_reviewerId_key"
ON "Review"("serviceRequestId", "reviewerId");