defmodule DoodlexWeb.ResumeHTML do
  use DoodlexWeb, :html

  def index(assigns) do
    ~H"""
    <main class="container">
      <div>
        <h3>
          Resume
        </h3>
        <p>
          <a href="/markdown/resume.pdf" download="resume_tyler_gregg.pdf">Download very official PDF resume here</a>
        </p>
        <p>
          Tyler Gregg is a frontend leaning full stack engineer with a passion for quality, automation, and creating business value. Experience in multiple organizations decomposing monolithic projects has helped him to hone skills useful in both legacy and modern applications. Tyler has skills across the entire stack, but a few set him apart:
        </p>
        <ul>
          <li>
            <strong>Passion for quality</strong>:  After owning quality from front to back in several roles, Tyler knows what combination of unit, integration, and UI tests an application needs. He has leveraged containerization and CICD pipelines to help himself and others deploy without fear.
          </li>
          <li>
            <strong>Extensive javascript tooling knowledge</strong>: Tyler has spent a lot of time at his last two roles configuring the layers of transpilers, linters, test suites and pipeline jobs that sit between a React application and production.
          </li>
          <li>
            <strong>A little bit of everything</strong>: Tyler has built applications spanning entire organizations, including node and elixir graphql servers, docker based local dev environments, internal Rust tools, and  most things frontend.  He’s never afraid to reach out across product and architecture boundaries to meet new people and explore their perspective.
          </li>
        </ul>
        <h4>
          Technical Skills
        </h4>
        <p>
          <strong>Frontend:</strong>
          HTML, CSS, Javascript, Typescript, Webpack, React, Redux, Apollo, Vue, NextJS
        </p>
        <p>
          <strong>Backend:</strong>
          NodeJS, Python, Elixir, LiveView, Rest APIs, Graphql, websockets, Postgres, MySQL, MongoDB, gRPC, RabbitMQ, Kafka
        </p>
        <p>
          <strong>Testing:</strong>
          Jest, Mocha, React Testing Library, ExUnit, Cypress, Selenium, Testcafe, Saucelabs
        </p>
        <p>
          <strong>Deployment:</strong> AWS Lambda, EC2, S3, SQS, Teamcity, Gitlab CI
        </p>
        <p>
          <strong>Development:</strong> Git, Docker, Linux
        </p>
        <h4>
          Experience
        </h4>
        <h5>
          Bill.com — Staff Software Engineer
        </h5>
        <p>
          MARCH  2021 - PRESENT
        </p>
        <ul>
          <li>
            Built integration microservices to help accountants onboard new customers, using React, Typescript, GraphQL, gRPC, Kafka, and Elixir.
          </li>
          <li>
            Moved to the architecture team, upgraded FE  monorepo from Webpack 4 to 5 and started moving select services out of monorepo.
          </li>
          <li>
            Key contributor in parent company integration strategy, leveraging Webpack module federation and microservice knowledge.
          </li>
          <li>
            Contributor to Rust internal CLI to automate engineer onboarding and management of Docker based organization-wide development environment.
          </li>
        </ul>
        <h5>
          Pluralsight  — Software Engineer
        </h5>
        <p>
          JUNE 2019 - MARCH 2021
        </p>
        <ul>
          <li>
            Develop React, Typescript, and nodeJS applications to provision customers access to Pluralsight. This includes free access and checkout.
          </li>
          <li>
            Collaborate with Microsoft, Google Cloud Platform, Amazon Marketplace, and other partners to provide custom subscription provisioning integrations.
          </li>
          <li>
            Deprecated and replaced a large part of Pluralsight’s monolith application with focused microservices. Personally coordinated and marshalled the cutover process.
          </li>
          <li>
            Build and maintain Docker development environments.  Integrated with Saucelabs to enable fully featured E2E testing in build pipelines.
          </li>
          <li>
            Comply with strict unit, integration, and E2E testing required by the organization’s SOX compliance policies for revenue services.
          </li>
        </ul>
        <h5>
          BuildingFit — Software Developer
        </h5>
        <p>
          NOVEMBER  2018 - JUNE 2019
        </p>
        <ul>
          <li>
            Developed and tested energy management dashboards with Vue, D3, nodeJS, Jest and Selenium.
          </li>
          <li>
            Mapped building HVAC systems using machine learning based tools. Built datasets to help train the model.
          </li>
        </ul>
        <h5>
          PROBAR — IT Specialist
        </h5>
        <p>
          APRIL 2017 - NOVEMBER 2018
        </p>
        <ul>
          <li>
            Primary IT technician managing 40 laptops and workstations.
          </li>
          <li>
            Primary Administrator for MS365, Box.com, and NetSuite CRM/ERP Systems.
          </li>
          <li>
            Maintained HTML, CSS, and JavaScript templates with backbone.js for a NetSuite SuiteCommerce Advanced webstore.
          </li>
          <li>
            Maintained and built features for WordPress marketing website.
          </li>
          <li>
            Built and hosted business intelligence dashboards with Microsoft PowerBI.
          </li>
        </ul>
        <h4>
          Education
        </h4>
        <p>
          <strong>Westminster College,</strong> Salt Lake City <br /> BS in Mathematics — May 2015
        </p>
        <h4>
          Links
        </h4>
        <ul>
          <li>
            <a href="https://www.linkedin.com/in/tyler-gregg-803317103/">linkedin</a>
          </li>
          <li>
            <a href="https://github.com/CallMeHK">GitHub</a>
          </li>
          <li>
            <a href="/markdown/resume.pdf" download="resume_tyler_gregg.pdf">PDF Resume</a>
          </li>
          <li>
            <a href="mailto:tyler.gregg.ma@gmail.com">tyler.gregg.ma@gmail.com</a>
          </li>
        </ul>
      </div>
    </main>
    """
  end
end
